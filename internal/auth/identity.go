package auth

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/clock"
	"carpool/internal/domain"
)

var ErrIdentityInvalid = errors.New("auth: identity token is invalid")
var ErrIdentityConflict = errors.New("auth: identity is linked to another account")
var ErrIdentityTicket = errors.New("auth: identity signup ticket is invalid")

// ErrNoLoginPhone refuses the SMS flows to an account made with Google or
// Apple, which has no number to send to.
var ErrNoLoginPhone = errors.New("auth: the account has no login phone")

type IdentityProvider string

const (
	ProviderGoogle IdentityProvider = "google"
	ProviderApple  IdentityProvider = "apple"
)

// IdentityClaims contain only the stable subject and optional display name.
// Email is intentionally absent from this contract.
type IdentityClaims struct {
	Provider    IdentityProvider
	Subject     string
	DisplayName string
}

type IdentityTokenVerifier interface {
	Verify(context.Context, IdentityProvider, string) (IdentityClaims, error)
}

// FakeIdentityVerifier is the mock of Google and Apple, for tests and local
// development: the token "mock:<subject>" is that subject. It cannot be built
// unless the deployment allows mocks (config.MocksAllowed: ALLOW_MOCK_SERVICES).
type FakeIdentityVerifier struct{}

// NewFakeIdentityVerifier refuses when allow is false, so production cannot
// start the mock by accident.
func NewFakeIdentityVerifier(allow bool) (*FakeIdentityVerifier, error) {
	if !allow {
		return nil, errors.New("auth: the mock identity verifier needs ALLOW_MOCK_SERVICES=true")
	}
	return &FakeIdentityVerifier{}, nil
}

func (*FakeIdentityVerifier) Verify(_ context.Context, provider IdentityProvider, token string) (IdentityClaims, error) {
	subject, ok := strings.CutPrefix(token, "mock:")
	if !ok || strings.TrimSpace(subject) == "" {
		return IdentityClaims{}, ErrIdentityInvalid
	}
	return IdentityClaims{Provider: provider, Subject: subject}, nil
}

type IdentityService struct {
	pool  *pgxpool.Pool
	clock clock.Clock
}

func NewIdentityService(pool *pgxpool.Pool, c clock.Clock) *IdentityService {
	return &IdentityService{pool: pool, clock: c}
}

type IdentityResult struct {
	UserID      uuid.UUID
	Status      string
	SignupToken string
	ExpiresAt   time.Time
	DisplayName string
}

func (s *IdentityService) SignIn(ctx context.Context, claims IdentityClaims) (IdentityResult, error) {
	if err := validClaims(claims); err != nil {
		return IdentityResult{}, err
	}
	var result IdentityResult
	err := s.pool.QueryRow(ctx, `SELECT u.id, u.status FROM user_identities i JOIN users u ON u.id=i.user_id WHERE i.provider=$1 AND i.subject=$2`, claims.Provider, claims.Subject).Scan(&result.UserID, &result.Status)
	if err == nil {
		return result, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return IdentityResult{}, fmt.Errorf("auth: identity lookup: %w", err)
	}
	token, err := newTicket()
	if err != nil {
		return IdentityResult{}, err
	}
	expires := s.clock.Now().Add(SignupTTL)
	_, err = s.pool.Exec(ctx, `INSERT INTO identity_signup_tickets(token_hash,provider,subject,display_name,expires_at) VALUES($1,$2,$3,$4,$5) ON CONFLICT (provider,subject) DO UPDATE SET token_hash=excluded.token_hash, display_name=excluded.display_name, expires_at=excluded.expires_at, used_at=NULL`, hashTicket(token), claims.Provider, claims.Subject, nullString(claims.DisplayName), expires)
	if err != nil {
		return IdentityResult{}, fmt.Errorf("auth: storing identity ticket: %w", err)
	}
	return IdentityResult{SignupToken: token, ExpiresAt: expires, DisplayName: claims.DisplayName}, nil
}

// Link gives an existing account a Google or Apple identity. One identity
// belongs to one account, and an account holds one per provider.
func (s *IdentityService) Link(ctx context.Context, userID uuid.UUID, claims IdentityClaims) error {
	if err := validClaims(claims); err != nil {
		return err
	}
	// FOR SHARE waits for a deletion of the account in progress, so a deleted
	// account is never left holding an identity.
	tag, err := s.pool.Exec(ctx, `
		INSERT INTO user_identities(user_id,provider,subject)
		SELECT id,$2,$3 FROM users WHERE id=$1 AND status='active' FOR SHARE
		ON CONFLICT DO NOTHING`, userID, claims.Provider, claims.Subject)
	if err != nil {
		return fmt.Errorf("auth: linking identity: %w", err)
	}
	if tag.RowsAffected() == 1 {
		return nil
	}
	var owner uuid.UUID
	err = s.pool.QueryRow(ctx, `SELECT user_id FROM user_identities WHERE provider=$1 AND subject=$2`, claims.Provider, claims.Subject).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && owner != userID) {
		return ErrIdentityConflict
	}
	if err != nil {
		return fmt.Errorf("auth: identity lookup: %w", err)
	}
	return nil
}

func (s *IdentityService) Complete(ctx context.Context, token, name string, regionID uuid.UUID, born domain.Date, afterCreate func(context.Context, pgx.Tx, uuid.UUID) error) (uuid.UUID, error) {
	if strings.TrimSpace(token) == "" || strings.TrimSpace(name) == "" {
		return uuid.Nil, ErrIdentityTicket
	}
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return uuid.Nil, err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	var provider IdentityProvider
	var subject string
	err = tx.QueryRow(ctx, `SELECT provider,subject FROM identity_signup_tickets WHERE token_hash=$1 AND used_at IS NULL AND expires_at>$2 FOR UPDATE`, hashTicket(token), s.clock.Now()).Scan(&provider, &subject)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, ErrIdentityTicket
	}
	if err != nil {
		return uuid.Nil, err
	}
	id := uuid.New()
	_, err = tx.Exec(ctx, `INSERT INTO users(id,phone,name,home_region_id,date_of_birth) VALUES($1,NULL,$2,$3,make_date($4,$5,$6))`, id, name, regionID, born.Year, int(born.Month), born.Day)
	if err != nil {
		return uuid.Nil, fmt.Errorf("auth: creating identity account: %w", err)
	}
	_, err = tx.Exec(ctx, `INSERT INTO user_identities(user_id,provider,subject) VALUES($1,$2,$3)`, id, provider, subject)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		// Linked to another account since the ticket was issued.
		return uuid.Nil, ErrIdentityConflict
	}
	if err != nil {
		return uuid.Nil, err
	}
	if afterCreate != nil {
		if err := afterCreate(ctx, tx, id); err != nil {
			return uuid.Nil, err
		}
	}
	tag, err := tx.Exec(ctx, `UPDATE identity_signup_tickets SET used_at=$2 WHERE token_hash=$1 AND used_at IS NULL`, hashTicket(token), s.clock.Now())
	if err != nil || tag.RowsAffected() != 1 {
		return uuid.Nil, ErrIdentityTicket
	}
	if err = tx.Commit(ctx); err != nil {
		return uuid.Nil, err
	}
	return id, nil
}

func validClaims(c IdentityClaims) error {
	if c.Provider != ProviderGoogle && c.Provider != ProviderApple {
		return ErrIdentityInvalid
	}
	if strings.TrimSpace(c.Subject) == "" || len(c.Subject) > 512 {
		return ErrIdentityInvalid
	}
	return nil
}
func nullString(v string) any {
	if strings.TrimSpace(v) == "" {
		return nil
	}
	return v
}
