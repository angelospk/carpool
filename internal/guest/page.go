package guest

import (
	"context"
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/notices"
	"carpool/internal/outbox"
)

// View is what a guest's own page knows.
type View struct {
	Status              string
	StopSlug, StopLabel string
	Destination, Code   string
	Seats               int
	ExpiresAt           time.Time
	// Named is true when the guest asked for one departure.
	Named bool

	// The rest is filled in only once a driver has taken the guest on.
	Depart                     time.Time
	Driver, Gender             string
	Make, Model, Colour, Plate string
	RideCancelled, RideDone    bool
}

// View reads a request by the secret of its page.
func (s *Service) View(ctx context.Context, token string) (View, error) {
	now := s.Clock.Now()
	v := View{Code: Code(token)}
	var depart *time.Time
	var rideStatus, driver, gender, mk, model, colour, plate string
	err := s.Pool.QueryRow(ctx, `
		SELECT g.status, s.slug, s.label, COALESCE(g.destination, ''), g.seats, g.expires_at,
		       g.ride_id IS NOT NULL, o.depart_earliest, COALESCE(o.status, ''),
		       COALESCE(u.name, ''), COALESCE(u.gender, ''),
		       COALESCE(v.make, ''), COALESCE(v.model, ''), COALESCE(v.colour, ''), COALESCE(v.plate, '')
		  FROM guest_requests g
		  JOIN guest_stops s ON s.id = g.stop_id
		  LEFT JOIN trip_occurrences o ON o.id = g.booked_id AND g.status = 'accepted'
		  LEFT JOIN users u ON u.id = g.driver_id AND o.id IS NOT NULL
		  LEFT JOIN vehicles v ON v.id = o.vehicle_id
		 WHERE g.token_hash = $1`, digest(token)).
		Scan(&v.Status, &v.StopSlug, &v.StopLabel, &v.Destination, &v.Seats, &v.ExpiresAt,
			&v.Named, &depart, &rideStatus, &driver, &gender, &mk, &model, &colour, &plate)
	if errors.Is(err, pgx.ErrNoRows) {
		return v, ErrNotFound
	}
	if err != nil {
		return v, err
	}
	if (v.Status == "open" || v.Status == "contacted") && !v.ExpiresAt.After(now) {
		v.Status = "expired"
	}
	if depart != nil {
		v.Depart = *depart
		v.Driver, _, _ = strings.Cut(driver, " ")
		v.Gender, v.Make, v.Model, v.Colour, v.Plate = gender, mk, model, colour, plate
		v.RideCancelled = rideStatus == "cancelled"
		v.RideDone = rideStatus == "completed"
	}
	return v, nil
}

// Widen gives up on the departure the guest named and asks whoever passes.
func (s *Service) Widen(ctx context.Context, token string) error {
	now := s.Clock.Now()
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	var id uuid.UUID
	err = tx.QueryRow(ctx, `
		UPDATE guest_requests SET ride_id = NULL
		 WHERE token_hash = $1 AND status = 'open' AND expires_at > $2 RETURNING id`, digest(token), now).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	if err := notify(ctx, tx, id, now); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// Cancel withdraws a request. A seat already given goes back to the departure.
func (s *Service) Cancel(ctx context.Context, token string) error {
	now := s.Clock.Now()
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// The departure is locked before the request, as Accept does.
	var id uuid.UUID
	var booked *uuid.UUID
	err = tx.QueryRow(ctx, `SELECT id, booked_id FROM guest_requests WHERE token_hash = $1`, digest(token)).Scan(&id, &booked)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	var rideStatus string
	var depart time.Time
	if booked != nil {
		if err := tx.QueryRow(ctx, `SELECT status, depart_earliest FROM trip_occurrences WHERE id = $1 FOR UPDATE`,
			*booked).Scan(&rideStatus, &depart); err != nil {
			return err
		}
	}
	var status string
	var seats int
	var bookedNow, driver *uuid.UUID
	if err := tx.QueryRow(ctx, `SELECT status, seats, booked_id, driver_id FROM guest_requests WHERE id = $1 FOR UPDATE`,
		id).Scan(&status, &seats, &bookedNow, &driver); err != nil {
		return err
	}
	// Accepted between the two reads: the departure is not locked, so say no
	// and let the page be read again.
	if bookedNow != nil && booked == nil {
		return ErrNotFound
	}
	switch status {
	case "open", "contacted":
	case "accepted":
		if rideStatus == "scheduled" {
			if !depart.After(now) {
				return ErrDeparted
			}
			if _, err := tx.Exec(ctx, `UPDATE trip_occurrences SET seats_free = seats_free + $2, updated_at = now() WHERE id = $1`,
				*booked, seats); err != nil {
				return err
			}
			if err := outbox.WakeAll(ctx, tx, []uuid.UUID{*booked}, "seat_returned", now); err != nil {
				return err
			}
			if driver != nil {
				m, err := notices.GuestGone(*driver, id, *booked)
				if err != nil {
					return err
				}
				if err := outbox.Enqueue(ctx, tx, m, now); err != nil {
					return err
				}
			}
		} else if rideStatus != "cancelled" {
			return ErrDeparted
		}
	default:
		return ErrNotFound
	}
	if _, err := tx.Exec(ctx, `UPDATE guest_requests SET status = 'cancelled' WHERE id = $1`, id); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// Report keeps the request past the next day and records why. Once per request.
func (s *Service) Report(ctx context.Context, token, reason string) error {
	reason = strings.TrimSpace(reason)
	if reason == "" || utf8.RuneCountInString(reason) > 500 {
		return ErrInvalid
	}
	var id uuid.UUID
	err := s.Pool.QueryRow(ctx, `SELECT id FROM guest_requests WHERE token_hash = $1`, digest(token)).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	_, err = s.Pool.Exec(ctx, `
		INSERT INTO guest_reports (request_id, reason, created_at) VALUES ($1, $2, $3)
		ON CONFLICT (request_id) DO NOTHING`, id, reason, s.Clock.Now())
	return err
}
