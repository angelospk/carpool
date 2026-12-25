package tripday

import (
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"
)

const (
	// trustBefore and trustAfter are how far round the departure one person can
	// vouch for the other.
	trustBefore = time.Hour
	trustAfter  = 24 * time.Hour
	// checksNeeded matches is_verified in the database (migration 00054).
	checksNeeded = 3
	// lateCancel is how close to the departure a cancellation is a broken date.
	lateCancel = 24 * time.Hour
)

// MarkTrust is either side of a booking saying the other is who they say.
// same=false writes nothing: there is no mark against anybody.
func (s *Service) MarkTrust(ctx context.Context, userID, booking uuid.UUID, same bool) error {
	b, err := load(ctx, s.Pool, booking, false)
	if err != nil {
		return err
	}
	var other uuid.UUID
	switch userID {
	case b.driver:
		other = b.passenger
	case b.passenger:
		other = b.driver
	default:
		return ErrNotFound
	}
	if b.status != "confirmed" && b.status != "completed" {
		return ErrNotFound
	}
	now := s.Now()
	if b.tripStatus == "cancelled" || now.Before(b.earliest.Add(-trustBefore)) || now.After(b.latest.Add(trustAfter)) {
		return ErrNotNow
	}
	if !same {
		return nil
	}
	// Nothing is written about an account that has been erased.
	if _, err := s.Pool.Exec(ctx, `
		INSERT INTO trust_marks (user_id, by_user, occurrence_id, created_at, expires_at)
		SELECT id, $2, $3, $4, $5 FROM users WHERE id = $1 AND status <> 'deleted'
		ON CONFLICT (user_id, by_user) DO UPDATE SET
			occurrence_id = EXCLUDED.occurrence_id, created_at = EXCLUDED.created_at,
			expires_at = EXCLUDED.expires_at`,
		other, userID, b.occurrence, now, now.AddDate(1, 0, 0)); err != nil {
		return fmt.Errorf("tripday: recording the mark: %w", err)
	}
	return nil
}

// Check is one person who vouched, and when.
type Check struct {
	Name string    `json:"name"`
	At   time.Time `json:"at"`
}

// Trust is what a person is shown about their own standing.
type Trust struct {
	Checks       int     `json:"checks"`
	Needed       int     `json:"needed"`
	Verified     bool    `json:"verified"`
	CheckedBy    []Check `json:"checked_by"`
	RatingsCount int     `json:"ratings_count"`
	RidesKept    int     `json:"rides_kept"`
	RidesTotal   int     `json:"rides_total"`
}

// MyTrust reads it. A ride kept is one that was completed. The total adds the
// ones broken: called off by this person within a day of leaving, or a no-show.
// A driver's departure counts once, however many seats it had.
func (s *Service) MyTrust(ctx context.Context, userID uuid.UUID) (Trust, error) {
	out := Trust{Needed: checksNeeded, CheckedBy: []Check{}}
	rows, err := s.Pool.Query(ctx, `
		SELECT u.name, m.created_at FROM trust_marks m JOIN users u ON u.id = m.by_user
		 WHERE m.user_id = $1 AND m.expires_at > $2 ORDER BY m.created_at, u.name`, userID, s.Now())
	if err != nil {
		return Trust{}, fmt.Errorf("tripday: reading the marks: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var c Check
		if err := rows.Scan(&c.Name, &c.At); err != nil {
			return Trust{}, fmt.Errorf("tripday: reading a mark: %w", err)
		}
		out.CheckedBy = append(out.CheckedBy, c)
	}
	if err := rows.Err(); err != nil {
		return Trust{}, fmt.Errorf("tripday: reading the marks: %w", err)
	}
	out.Checks = len(out.CheckedBy)
	out.Verified = out.Checks >= checksNeeded

	if err := s.Pool.QueryRow(ctx, `
		WITH mine AS (
			SELECT o.id, b.status,
			       b.status = CASE WHEN b.passenger_id = $1 THEN 'cancelled_by_passenger' ELSE 'cancelled_by_driver' END
			         AND b.updated_at > o.depart_earliest - $2::interval AS late,
			       b.passenger_id = $1 AS rode
			  FROM bookings b
			  JOIN trip_occurrences o ON o.id = b.occurrence_id
			  JOIN route_templates t ON t.id = o.template_id
			 WHERE b.passenger_id = $1 OR t.driver_id = $1
		)
		SELECT (SELECT count(*) FROM visible_ratings WHERE ratee_id = $1),
		       count(DISTINCT id) FILTER (WHERE status = 'completed'),
		       count(DISTINCT id) FILTER (WHERE status = 'completed' OR late OR (status = 'no_show' AND rode))
		  FROM mine`, userID, lateCancel).Scan(&out.RatingsCount, &out.RidesKept, &out.RidesTotal); err != nil {
		return Trust{}, fmt.Errorf("tripday: counting the rides: %w", err)
	}
	return out, nil
}
