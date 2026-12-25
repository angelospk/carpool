package auth

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/clock"
	"carpool/internal/domain"
)

var ErrIdentityInvalid = errors.New("auth: identity token is invalid")
var ErrIdentityConflict = errors.New("auth: identity is linked to another account")
var ErrIdentityTicket = errors.New("auth: identity signup ticket is invalid")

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

// FakeIdentityVerifier is for tests and local development. It refuses to verify
// when allow is false, which prevents accidental use in production.
type FakeIdentityVerifier struct {
	allow  bool
	tokens map[string]IdentityClaims
}

func NewFakeIdentityVerifier(allow bool) *FakeIdentityVerifier {
	return &FakeIdentityVerifier{allow: allow, tokens: make(map[string]IdentityClaims)}
}
func (f *FakeIdentityVerifier) Add(token string, claims IdentityClaims) { f.tokens[token] = claims }
func (f *FakeIdentityVerifier) Verify(_ context.Context, provider IdentityProvider, token string) (IdentityClaims, error) {
	if !f.allow {
		return IdentityClaims{}, errors.New("auth: fake identity verifier disabled")
	}
	c, ok := f.tokens[token]
	if !ok || c.Provider != provider || strings.TrimSpace(c.Subject) == "" {
		return IdentityClaims{}, ErrIdentityInvalid
	}
	return c, nil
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

func (s *IdentityService) Link(ctx context.Context, userID uuid.UUID, claims IdentityClaims) error {
	if err := validClaims(claims); err != nil {
		return err
	}
	var owner uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT user_id FROM user_identities WHERE provider=$1 AND subject=$2`, claims.Provider, claims.Subject).Scan(&owner)
	if err == nil {
		if owner == userID {
			return nil
		}
		return ErrIdentityConflict
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("auth: identity lookup: %w", err)
	}
	_, err = s.pool.Exec(ctx, `INSERT INTO user_identities(user_id,provider,subject) VALUES($1,$2,$3)`, userID, claims.Provider, claims.Subject)
	if err != nil {
		return fmt.Errorf("auth: linking identity: %w", err)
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
	var display *string
	err = tx.QueryRow(ctx, `SELECT provider,subject,display_name FROM identity_signup_tickets WHERE token_hash=$1 AND used_at IS NULL AND expires_at>$2 FOR UPDATE`, hashTicket(token), s.clock.Now()).Scan(&provider, &subject, &display)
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

// NewIdentityToken returns a high-entropy opaque token for test providers.
func NewIdentityToken() string {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return ""
	}
	return base64.RawURLEncoding.EncodeToString(raw)
}
