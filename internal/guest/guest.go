// Package guest contains the rules for anonymous stop requests.
package guest

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"math/big"
	"net"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var (
	ErrNotFound    = errors.New("guest request not found")
	ErrLimit       = errors.New("guest request limit reached")
	ErrAlreadyOpen = errors.New("guest already has an open request")
	ErrNotEligible = errors.New("driver is not eligible for guest requests")
	ErrNoDeparture = errors.New("guest request has no departure")
	ErrNoSeats     = errors.New("departure has no seats")
)

type Service struct {
	Pool *pgxpool.Pool
	Now  func() time.Time
}

func (s *Service) now() time.Time {
	if s.Now != nil {
		return s.Now()
	}
	return time.Now()
}
func hash(v string) []byte { h := sha256.Sum256([]byte(v)); return h[:] }
func randomString(n int) (string, error) {
	b := make([]byte, n)
	if _, e := rand.Read(b); e != nil {
		return "", e
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

func randomCode() (string, error) {
	n, err := rand.Int(rand.Reader, big.NewInt(10000))
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("%04d", n.Int64()), nil
}

type Stop struct {
	ID          uuid.UUID
	Slug, Label string
}

func (s *Service) CreateStop(ctx context.Context, slug, label string, latitude, longitude *float64) (Stop, error) {
	var x Stop
	err := s.Pool.QueryRow(ctx, `INSERT INTO guest_stops(slug,label,latitude,longitude) VALUES($1,$2,$3,$4) RETURNING id,slug,label`, slug, label, latitude, longitude).Scan(&x.ID, &x.Slug, &x.Label)
	return x, err
}

type Option struct {
	ID          uuid.UUID
	Destination string
	Depart      string
	Seats       int
	Amount      *float64
}
type Request struct {
	ID                             uuid.UUID
	Token                          string
	Stop, Destination, Name, Phone string
	WaitUntil                      *time.Time
	Seats                          int
	Amount                         *float64
	Status                         string
	Code                           string
	DriverID                       *uuid.UUID
	CreatedAt                      time.Time
	OccurrenceID                   *uuid.UUID
}

func (s *Service) Stop(ctx context.Context, slug string) (Stop, error) {
	var x Stop
	e := s.Pool.QueryRow(ctx, `SELECT id,slug,label FROM guest_stops WHERE slug=$1 AND active`, slug).Scan(&x.ID, &x.Slug, &x.Label)
	if errors.Is(e, pgx.ErrNoRows) {
		return x, ErrNotFound
	}
	return x, e
}
func (s *Service) Options(ctx context.Context, stop uuid.UUID) ([]Option, error) {
	rows, e := s.Pool.Query(ctx, `SELECT o.id,destination,to_char(depart_earliest AT TIME ZONE 'Europe/Athens','HH24:MI'),seats_free,own_price_eur FROM trip_occurrences o JOIN route_templates t ON t.id=o.template_id WHERE o.status='scheduled' AND o.depart_earliest>now() AND ST_DWithin(t.origin::geography,(SELECT ST_SetSRID(ST_MakePoint(longitude,latitude),4326)::geography FROM guest_stops WHERE id=$1),5000) ORDER BY o.depart_earliest LIMIT 50`, stop)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	var out []Option
	for rows.Next() {
		var x Option
		if e = rows.Scan(&x.ID, &x.Destination, &x.Depart, &x.Seats, &x.Amount); e != nil {
			return nil, e
		}
		out = append(out, x)
	}
	return out, rows.Err()
}

func (s *Service) Create(ctx context.Context, slug, phone, device, ip, destination, name string, wait *time.Time, seats int, amount *float64, occurrence *uuid.UUID) (Request, error) {
	if seats < 1 || seats > 4 || strings.TrimSpace(name) == "" || strings.TrimSpace(destination) == "" {
		return Request{}, fmt.Errorf("invalid guest request")
	}
	stop, e := s.Stop(ctx, slug)
	if e != nil {
		return Request{}, e
	}
	if net.ParseIP(ip) == nil {
		ip = "0.0.0.0"
	}
	now := s.now()
	ph, dh, ih := hash(phone), hash(device), net.ParseIP(ip)
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		return Request{}, e
	}
	defer tx.Rollback(ctx)
	if _, e = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0)), pg_advisory_xact_lock(hashtextextended($2,0)), pg_advisory_xact_lock(hashtextextended($3,0))`, phone, device, ip); e != nil {
		return Request{}, e
	}
	var n int
	if e = tx.QueryRow(ctx, `SELECT count(*) FROM guest_requests WHERE created_at >= $1 - interval '1 day' AND (phone_hash=$2 OR device_hash=$3 OR ip=$4)`, now, ph, dh, ih).Scan(&n); e != nil {
		return Request{}, e
	}
	if n >= 5 {
		return Request{}, ErrLimit
	}
	var open bool
	e = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM guest_requests WHERE (phone_hash=$1 OR device_hash=$2) AND status IN ('open','contacted'))`, ph, dh).Scan(&open)
	if e != nil {
		return Request{}, e
	}
	if open {
		return Request{}, ErrAlreadyOpen
	}
	token, e := randomString(24)
	if e != nil {
		return Request{}, e
	}
	code, e := randomCode()
	if e != nil {
		return Request{}, e
	}
	codeHash := hash(code)
	var r Request
	e = tx.QueryRow(ctx, `INSERT INTO guest_requests(token_hash,stop_id,phone,phone_hash,device_hash,ip,destination,guest_name,wait_until,seats,amount_eur,code_hash,occurrence_id) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13) RETURNING id,status,created_at`, hash(token), stop.ID, phone, ph, dh, ih, destination, name, wait, seats, amount, codeHash, occurrence).Scan(&r.ID, &r.Status, &r.CreatedAt)
	if e != nil {
		return Request{}, e
	}
	r.Token = token
	r.Stop = stop.Label
	r.Destination = destination
	r.Name = name
	r.Phone = phone
	r.WaitUntil = wait
	r.Seats = seats
	r.Amount = amount
	r.Code = code
	if e = tx.Commit(ctx); e != nil {
		return Request{}, e
	}
	return r, nil
}
func (s *Service) ByToken(ctx context.Context, token string) (Request, error) {
	var r Request
	e := s.Pool.QueryRow(ctx, `SELECT id,phone,destination,guest_name,wait_until,seats,amount_eur,status,driver_id,created_at FROM guest_requests WHERE token_hash=$1 AND expires_at>now()`, hash(token)).Scan(&r.ID, &r.Phone, &r.Destination, &r.Name, &r.WaitUntil, &r.Seats, &r.Amount, &r.Status, &r.DriverID, &r.CreatedAt)
	if errors.Is(e, pgx.ErrNoRows) {
		return r, ErrNotFound
	}
	r.Token = token
	return r, e
}
func (s *Service) Pending(ctx context.Context, driver uuid.UUID) ([]Request, error) {
	rows, e := s.Pool.Query(ctx, `SELECT g.id,''::text,g.destination,''::text,g.wait_until,g.seats,g.amount_eur,g.status,g.created_at FROM guest_requests g JOIN user_privacy p ON p.user_id=$1 AND p.seen_layer=4 JOIN users u ON u.id=p.user_id WHERE g.status IN ('open','contacted') AND g.expires_at>now() AND g.driver_id IS NULL AND NOT p.verified_only AND NOT p.allies_only AND NOT u.women_only ORDER BY g.created_at LIMIT 50`, driver)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	var out []Request
	for rows.Next() {
		var r Request
		if e = rows.Scan(&r.ID, &r.Phone, &r.Destination, &r.Name, &r.WaitUntil, &r.Seats, &r.Amount, &r.Status, &r.CreatedAt); e != nil {
			return nil, e
		}
		out = append(out, r)
	}
	return out, rows.Err()
}
func (s *Service) Reveal(ctx context.Context, id, driver uuid.UUID) (string, error) {
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		return "", e
	}
	defer tx.Rollback(ctx)
	var eligible bool
	e = tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM user_privacy p JOIN users u ON u.id=p.user_id WHERE p.user_id=$1 AND p.seen_layer=4 AND NOT p.verified_only AND NOT p.allies_only AND NOT u.women_only)`, driver).Scan(&eligible)
	if e != nil {
		return "", e
	}
	if !eligible {
		return "", ErrNotEligible
	}
	var phone string
	e = tx.QueryRow(ctx, `UPDATE guest_requests SET driver_id=$2,status='contacted',contacted_at=COALESCE(contacted_at,now()),updated_at=now() WHERE id=$1 AND status IN ('open','contacted') AND (driver_id IS NULL OR driver_id=$2) RETURNING phone`, id, driver).Scan(&phone)
	if errors.Is(e, pgx.ErrNoRows) {
		return "", ErrNotFound
	}
	if e != nil {
		return "", e
	}
	if _, e = tx.Exec(ctx, `INSERT INTO guest_reveals(request_id,driver_id) VALUES($1,$2) ON CONFLICT (request_id,driver_id) DO NOTHING`, id, driver); e != nil {
		return "", e
	}
	if e = tx.Commit(ctx); e != nil {
		return "", e
	}
	return phone, nil
}
func (s *Service) Answer(ctx context.Context, id, driver uuid.UUID, code string, accept bool) error {
	var h []byte
	var attempts int
	var occurrence *uuid.UUID
	e := s.Pool.QueryRow(ctx, `SELECT g.code_hash,g.wrong_code_attempts,g.occurrence_id FROM guest_requests g JOIN user_privacy p ON p.user_id=$2 AND p.seen_layer=4 JOIN users u ON u.id=p.user_id WHERE g.id=$1 AND g.driver_id=$2 AND NOT p.verified_only AND NOT p.allies_only AND NOT u.women_only`, id, driver).Scan(&h, &attempts, &occurrence)
	if errors.Is(e, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if !equal(h, hash(code)) {
		_, _ = s.Pool.Exec(ctx, `UPDATE guest_requests SET wrong_code_attempts=wrong_code_attempts+1,status=CASE WHEN wrong_code_attempts+1 >= 5 THEN 'expired' ELSE status END,updated_at=now() WHERE id=$1`, id)
		return fmt.Errorf("invalid code")
	}
	status := "declined"
	if accept {
		if occurrence == nil {
			return ErrNoDeparture
		}
		tx, err := s.Pool.Begin(ctx)
		if err != nil {
			return err
		}
		defer tx.Rollback(ctx)
		var seats int
		if err = tx.QueryRow(ctx, `SELECT seats FROM guest_requests WHERE id=$1 FOR UPDATE`, id).Scan(&seats); err != nil {
			return err
		}
		var free int
		if err = tx.QueryRow(ctx, `UPDATE trip_occurrences SET seats_free=seats_free-$2 WHERE id=$1 AND status='scheduled' AND seats_free >= $2 RETURNING seats_free`, *occurrence, seats).Scan(&free); errors.Is(err, pgx.ErrNoRows) {
			return ErrNoSeats
		}
		if err != nil {
			return err
		}
		status = "accepted"
		if _, err = tx.Exec(ctx, `UPDATE guest_requests SET status=$3,accepted_at=now(),updated_at=now() WHERE id=$1 AND driver_id=$2 AND status='contacted'`, id, driver, status); err != nil {
			return err
		}
		return tx.Commit(ctx)
	}
	_, e = s.Pool.Exec(ctx, `UPDATE guest_requests SET status=$3,accepted_at=CASE WHEN $3='accepted' THEN now() ELSE accepted_at END,updated_at=now() WHERE id=$1 AND driver_id=$2 AND status='contacted'`, id, driver, status)
	return e
}

func (s *Service) Cancel(ctx context.Context, token string) error {
	tag, err := s.Pool.Exec(ctx, `UPDATE guest_requests SET status='cancelled', updated_at=now() WHERE token_hash=$1 AND status IN ('open','contacted')`, hash(token))
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}

func (s *Service) Report(ctx context.Context, token, reason string) error {
	var id uuid.UUID
	if err := s.Pool.QueryRow(ctx, `SELECT id FROM guest_requests WHERE token_hash=$1`, hash(token)).Scan(&id); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrNotFound
		}
		return err
	}
	_, err := s.Pool.Exec(ctx, `INSERT INTO guest_reports(request_id, reason) VALUES($1,$2)`, id, reason)
	return err
}
func equal(a, b []byte) bool { return string(a) == string(b) }
