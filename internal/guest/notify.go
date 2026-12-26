package guest

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/notices"
	"carpool/internal/outbox"
)

// waitingSQL is each driver who may still be rung about request $1 at time $2,
// with the departure that would take them: who Pending would show it to,
// without those who muted notifications.
func waitingSQL() string {
	return `
	SELECT DISTINCT ON (t.driver_id) t.driver_id, o.id
	  FROM guest_requests g
	  JOIN guest_stops s ON s.id = g.stop_id
	  JOIN trip_occurrences o ON ` + fits("$2") + `
	  JOIN route_templates t ON t.id = o.template_id
	 WHERE g.id = $1 AND g.status = 'open' AND g.expires_at > $2
	   AND NOT (t.driver_id = ANY (g.declined_by))
	   AND NOT EXISTS (SELECT 1 FROM driver_profiles p WHERE p.user_id = t.driver_id AND p.notifications_muted)`
}

// notify queues a push to every driver who may see the request. The key is the
// request and the driver, so asking again tells only those not told yet.
func notify(ctx context.Context, tx pgx.Tx, id uuid.UUID, now time.Time) error {
	rows, err := tx.Query(ctx, waitingSQL()+` ORDER BY t.driver_id, o.depart_earliest`, id, now)
	if err != nil {
		return err
	}
	type told struct{ Driver, Ride uuid.UUID }
	list, err := pgx.CollectRows(rows, pgx.RowToStructByPos[told])
	if err != nil {
		return err
	}
	for _, x := range list {
		m, err := notices.Waiting(x.Driver, id, x.Ride)
		if err != nil {
			return err
		}
		if err := outbox.Enqueue(ctx, tx, m, now); err != nil {
			return err
		}
	}
	return nil
}

// Waiting reports whether a queued push about the request is still worth
// sending to this driver.
func Waiting(ctx context.Context, pool *pgxpool.Pool, id, driver uuid.UUID, now time.Time) (bool, error) {
	var ok bool
	err := pool.QueryRow(ctx, `SELECT EXISTS (`+waitingSQL()+` AND t.driver_id = $3)`, id, now, driver).Scan(&ok)
	return ok, err
}

// Aboard is a guest a driver took on one departure.
type Aboard struct {
	ID    uuid.UUID
	Name  string
	Seats int
	// Status is accepted or cancelled.
	Status string
	// Phone is set only for a seat still held whose number this driver was
	// shown.
	Phone *string
}

// Aboard lists the guests of a departure, for its driver. The janitor empties
// the name the next day, and then the guest is not listed.
func (s *Service) Aboard(ctx context.Context, driver, occurrence uuid.UUID) ([]Aboard, error) {
	var mine bool
	err := s.Pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM trip_occurrences o
		JOIN route_templates t ON t.id = o.template_id WHERE o.id = $1 AND t.driver_id = $2)`,
		occurrence, driver).Scan(&mine)
	if err != nil {
		return nil, err
	}
	if !mine {
		return nil, ErrNotFound
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT g.id, g.guest_name, g.seats, g.status,
		       CASE WHEN g.status = 'accepted' AND EXISTS (
		                 SELECT 1 FROM guest_reveals r WHERE r.request_id = g.id AND r.driver_id = $2)
		            THEN g.phone END
		  FROM guest_requests g
		 WHERE g.booked_id = $1 AND g.driver_id = $2 AND g.status IN ('accepted','cancelled')
		   AND g.guest_name IS NOT NULL
		 ORDER BY g.created_at`, occurrence, driver)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (a Aboard, err error) {
		err = row.Scan(&a.ID, &a.Name, &a.Seats, &a.Status, &a.Phone)
		a.Name, _, _ = strings.Cut(a.Name, " ")
		return a, err
	})
}
