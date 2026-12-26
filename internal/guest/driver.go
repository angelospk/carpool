package guest

import (
	"context"
	"crypto/subtle"
	"errors"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// Pending is one question for one driver. It has no phone: that is Reveal.
type Pending struct {
	ID          uuid.UUID
	Name, Stop  string
	Destination string
	Seats       int
	// Depart and Amount are of the departure of this driver that would take
	// them; nil when a claimed request no longer fits any.
	Depart    *time.Time
	Amount    *float64
	ExpiresAt time.Time
	// Revealed is true when this driver already has the phone.
	Revealed bool
}

// rideFor is the departure of driver $1 that would take request g at time $2.
func rideFor() string {
	return `
	SELECT o.id, o.depart_earliest, ` + amountSQL + ` AS amount
	  FROM trip_occurrences o
	  JOIN route_templates t ON t.id = o.template_id
	 WHERE t.driver_id = $1 AND ` + fits("$2") + `
	 ORDER BY o.depart_earliest LIMIT 1`
}

// fits is that departure o can take request g, made at stop s.
func fits(now string) string {
	return `(o.id = g.ride_id OR (g.ride_id IS NULL AND o.depart_earliest <= g.expires_at AND ` + nearStopSQL("s") + `))
	   AND ` + takable(now) + `
	   AND ` + seatsLeft(now) + ` >= g.seats`
}

// mine is what driver $1 may see: what they could take and nobody else holds,
// and what they already hold.
const mine = `g.expires_at > $2 AND (
	(g.status = 'contacted' AND g.driver_id = $1)
	OR (g.status = 'open' AND NOT ($1 = ANY (g.declined_by)) AND d.id IS NOT NULL))`

func pendingQuery() string {
	return `
	SELECT g.id, g.guest_name, s.label, g.destination, g.seats, d.depart_earliest, d.amount,
	       g.expires_at, g.driver_id IS NOT DISTINCT FROM $1
	  FROM guest_requests g
	  JOIN guest_stops s ON s.id = g.stop_id
	  LEFT JOIN LATERAL (` + rideFor() + `) d ON true
	 WHERE ` + mine
}

// Pending lists the guests waiting on this driver.
func (s *Service) Pending(ctx context.Context, driver uuid.UUID) ([]Pending, error) {
	rows, err := s.Pool.Query(ctx, pendingQuery()+` AND g.phone IS NOT NULL ORDER BY g.created_at LIMIT 20`,
		driver, s.Clock.Now())
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (p Pending, err error) {
		err = row.Scan(&p.ID, &p.Name, &p.Stop, &p.Destination, &p.Seats, &p.Depart, &p.Amount, &p.ExpiresAt, &p.Revealed)
		return p, err
	})
}

// Reveal claims the request for this driver and gives them the phone. Every
// time it does, it is written down.
func (s *Service) Reveal(ctx context.Context, id, driver uuid.UUID) (string, error) {
	now := s.Clock.Now()
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return "", err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var status string
	var holder *uuid.UUID
	var phone *string
	err = tx.QueryRow(ctx, `SELECT status, driver_id, phone FROM guest_requests WHERE id = $1 FOR UPDATE`, id).
		Scan(&status, &holder, &phone)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrNotFound
	}
	if err != nil {
		return "", err
	}
	if phone == nil {
		return "", ErrNotFound
	}
	held := holder != nil && *holder == driver && (status == "contacted" || status == "accepted")
	if !held {
		var visible bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (`+pendingQuery()+` AND g.id = $3)`, driver, now, id).Scan(&visible); err != nil {
			return "", err
		}
		if !visible {
			return "", ErrNotFound
		}
		if _, err := tx.Exec(ctx, `UPDATE guest_requests SET status = 'contacted', driver_id = $2 WHERE id = $1`,
			id, driver); err != nil {
			return "", err
		}
	}
	if _, err := tx.Exec(ctx, `INSERT INTO guest_reveals (request_id, driver_id, revealed_at) VALUES ($1, $2, $3)`,
		id, driver, now); err != nil {
		return "", err
	}
	if err := tx.Commit(ctx); err != nil {
		return "", err
	}
	slog.Info("guest.revealed", "guest_request_id", id, "driver_id", driver)
	return *phone, nil
}

// checkCode spends one attempt. The row lock makes simultaneous guesses take
// turns, and a wrong one is committed before it is answered.
func (s *Service) checkCode(ctx context.Context, id, driver uuid.UUID, code string) error {
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var token, want []byte
	var wrong int
	err = tx.QueryRow(ctx, `
		SELECT token_hash, code_hash, wrong_codes FROM guest_requests
		 WHERE id = $1 AND driver_id = $2 AND status IN ('contacted','expired') AND expires_at > $3 FOR UPDATE`,
		id, driver, s.Clock.Now()).Scan(&token, &want, &wrong)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	if wrong >= maxWrongCode {
		return ErrLocked
	}
	if subtle.ConstantTimeCompare(want, codeDigest(token, code)) == 1 {
		return nil
	}
	if _, err := tx.Exec(ctx, `
		UPDATE guest_requests
		   SET wrong_codes = wrong_codes + 1,
		       status = CASE WHEN wrong_codes + 1 >= $2 THEN 'expired' ELSE status END
		 WHERE id = $1`, id, maxWrongCode); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	return ErrWrongCode
}

// Accept takes the guest on: the code must match, and the seats come off the
// departure in one transaction.
func (s *Service) Accept(ctx context.Context, id, driver uuid.UUID, code string) error {
	if err := s.checkCode(ctx, id, driver, code); err != nil {
		return err
	}
	now := s.Clock.Now()
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var ride uuid.UUID
	err = tx.QueryRow(ctx, `
		SELECT d.id FROM guest_requests g JOIN guest_stops s ON s.id = g.stop_id
		  JOIN LATERAL (`+rideFor()+`) d ON true
		 WHERE g.id = $3`, driver, now, id).Scan(&ride)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNoDeparture
	}
	if err != nil {
		return err
	}
	// The departure first, then the request: the order Cancel takes them in.
	var latest time.Time
	if err := tx.QueryRow(ctx, `SELECT depart_latest FROM trip_occurrences WHERE id = $1 FOR UPDATE`, ride).Scan(&latest); err != nil {
		return err
	}
	var seats int
	err = tx.QueryRow(ctx, `
		SELECT seats FROM guest_requests WHERE id = $1 AND driver_id = $2 AND status = 'contacted' FOR UPDATE`,
		id, driver).Scan(&seats)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	tag, err := tx.Exec(ctx, `
		UPDATE trip_occurrences o SET seats_free = o.seats_free - $2, updated_at = now()
		 WHERE o.id = $1 AND `+takable("$3")+` AND `+seatsLeft("$3")+` >= $2`, ride, seats, now)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNoSeats
	}
	// The page stays readable until the car has left.
	if _, err := tx.Exec(ctx, `
		UPDATE guest_requests SET status = 'accepted', booked_id = $2, expires_at = GREATEST(expires_at, $3)
		 WHERE id = $1`, id, ride, latest); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// Decline says no, before or after the call. A request for this driver's own
// departure is over; one for whoever passes goes back to the others. No seat
// was taken, so none is given back.
func (s *Service) Decline(ctx context.Context, id, driver uuid.UUID) error {
	now := s.Clock.Now()
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var named bool
	err = tx.QueryRow(ctx, `SELECT ride_id IS NOT NULL FROM guest_requests WHERE id = $1 FOR UPDATE`, id).Scan(&named)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	if err != nil {
		return err
	}
	var visible bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (`+pendingQuery()+` AND g.id = $3)`, driver, now, id).Scan(&visible); err != nil {
		return err
	}
	if !visible {
		return ErrNotFound
	}
	if _, err := tx.Exec(ctx, `
		UPDATE guest_requests
		   SET status = CASE WHEN $3 THEN 'declined' ELSE 'open' END,
		       driver_id = NULL, declined_by = array_append(declined_by, $2)
		 WHERE id = $1`, id, driver, named); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
