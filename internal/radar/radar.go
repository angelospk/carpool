// Package radar keeps what somebody is looking for and tells them when a ride
// they could join appears (specs/IDEAS.md §5).
//
// What a watch finds is what a search would: the same admission rule,
// ride_allowed, the same blocks, groups and free seats.
package radar

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/match"
	"carpool/internal/notices"
	"carpool/internal/outbox"
)

var (
	// ErrInvalid is a watch that cannot be kept.
	ErrInvalid = errors.New("radar: invalid watch")
	// ErrTooMany is one watch past the limit.
	ErrTooMany = errors.New("radar: too many watches")
	// ErrNotFound is a watch that is not the caller's.
	ErrNotFound = errors.New("radar: no such watch")
)

// MaxWatches bounds what one person keeps looking for.
const MaxWatches = 10

// quiet is how long one route stays silent for one watch after a push.
const quiet = 7 * 24 * time.Hour

// Point is a named place.
type Point struct {
	Lat   float64 `json:"lat"`
	Lon   float64 `json:"lon"`
	Label string  `json:"label"`
}

// Watch is one thing somebody looks for. No destination is anywhere.
type Watch struct {
	ID          uuid.UUID `json:"id"`
	Origin      Point     `json:"origin"`
	Destination *Point    `json:"destination"`
	// Days are 0 (Sunday) to 6; empty is any day.
	Days       []int16 `json:"days"`
	AfterMin   *int    `json:"after_min"`
	BeforeMin  *int    `json:"before_min"`
	MaxRoadMin *int    `json:"max_road_min"`
	Active     bool    `json:"active"`
	Hits       []Hit   `json:"hits"`
}

// Hit is a ride a watch found. Nothing in it says who drives.
type Hit struct {
	OccurrenceID     uuid.UUID `json:"occurrence_id"`
	OriginLabel      string    `json:"origin_label"`
	DestinationLabel string    `json:"destination_label"`
	DestinationLat   float64   `json:"destination_lat"`
	DestinationLon   float64   `json:"destination_lon"`
	DepartAt         time.Time `json:"depart_at"`
	SeatsFree        int       `json:"seats_free"`
}

func validPoint(p Point) bool {
	return p.Lat >= -90 && p.Lat <= 90 && p.Lon >= -180 && p.Lon <= 180 &&
		strings.TrimSpace(p.Label) != "" && len(p.Label) <= 200
}

func (w Watch) validate() error {
	minute := func(m *int) bool { return m == nil || (*m >= 0 && *m < 24*60) }
	ok := validPoint(w.Origin) && (w.Destination == nil || validPoint(*w.Destination)) &&
		minute(w.AfterMin) && minute(w.BeforeMin) && (w.MaxRoadMin == nil || *w.MaxRoadMin > 0) &&
		len(w.Days) <= 7 && !slices.ContainsFunc(w.Days, func(d int16) bool { return d < 0 || d > 6 })
	if !ok {
		return ErrInvalid
	}
	return nil
}

// matchSQL is every (watch, departure) pair a person could be told about. $1 is
// now; the caller narrows it with $2.
var matchSQL = `
	SELECT w.id, w.user_id, o.id, t.id, coalesce(t.origin_label, ''), coalesce(t.destination_label, ''),
	       ST_Y(t.destination), ST_X(t.destination), o.depart_earliest,
	       o.seats_free - ` + match.SeatsSpokenFor("o.id", "$1") + `
	  FROM ride_watches w
	  JOIN users wu ON wu.id = w.user_id AND wu.status = 'active'
	  JOIN trip_occurrences o ON o.status = 'scheduled' AND o.depart_earliest > $1
	  JOIN route_templates t ON t.id = o.template_id AND t.active
	  JOIN driver_profiles dp ON dp.user_id = t.driver_id AND NOT dp.notifications_muted
	  JOIN users du ON du.id = t.driver_id AND du.status = 'active'
	 WHERE w.active
	   AND t.driver_id <> w.user_id
	   AND o.seats_free - ` + match.SeatsSpokenFor("o.id", "$1") + ` > 0
	   AND NOT EXISTS (SELECT 1 FROM bookings bk WHERE bk.occurrence_id = o.id AND bk.passenger_id = w.user_id)
	   AND NOT EXISTS (SELECT 1 FROM blocks b
	                    WHERE (b.blocker_id = t.driver_id AND b.blocked_id = w.user_id)
	                       OR (b.blocker_id = w.user_id AND b.blocked_id = t.driver_id))
	   AND NOT ` + match.PassengerHolds("o", "w.user_id", "$1", "NULL") + `
	   -- ride_allowed is the costly check. CASE is the one order PostgreSQL keeps,
	   -- so it is asked only about cars inside the driver's radius.
	   AND CASE WHEN ST_DWithin(o.route_geom::geography, w.origin::geography, dp.notify_radius_km * 1000)
	             AND (w.destination IS NULL
	                  OR ST_DWithin(o.route_geom::geography, w.destination::geography, dp.notify_radius_km * 1000))
	            THEN ride_allowed(t.driver_id, w.user_id, o.id, NULL) ELSE false END
	   AND (t.group_id IS NULL OR EXISTS (SELECT 1 FROM group_members gm
	         WHERE gm.group_id = t.group_id AND gm.user_id = w.user_id AND gm.left_at IS NULL))
	   AND NOT EXISTS (SELECT 1 FROM watch_hits h
	                    WHERE h.watch_id = w.id AND h.occurrence_id = o.id AND h.dismissed_at IS NOT NULL)
	   AND (cardinality(w.days) = 0
	        OR extract(dow FROM o.depart_earliest AT TIME ZONE 'Europe/Athens')::smallint = ANY(w.days))
	   AND (w.after_min IS NULL OR extract(epoch FROM (o.depart_earliest AT TIME ZONE 'Europe/Athens')::time) >= w.after_min * 60)
	   AND (w.before_min IS NULL OR extract(epoch FROM (o.depart_earliest AT TIME ZONE 'Europe/Athens')::time) <= w.before_min * 60)
	   AND ST_DWithin(o.route_geom::geography, w.origin::geography, ` + match.MaxNotifyRadiusM + `)
	   AND (w.destination IS NULL OR (
	         (ST_LineLocatePoint(o.route_geom, ST_ClosestPoint(o.route_geom, w.destination))
	            - ST_LineLocatePoint(o.route_geom, ST_ClosestPoint(o.route_geom, w.origin))) * o.route_km >= 1.0))
	   AND (w.destination IS NOT NULL OR (
	         (1 - ST_LineLocatePoint(o.route_geom, ST_ClosestPoint(o.route_geom, w.origin))) * o.route_km >= 1.0
	         AND (w.max_road_min IS NULL
	              OR (1 - ST_LineLocatePoint(o.route_geom, ST_ClosestPoint(o.route_geom, w.origin))) * o.route_min <= w.max_road_min)))`

type found struct {
	Watch, User, Occurrence, Template uuid.UUID
	Origin, Destination               string
	Lat, Lon                          float64
	Departs                           time.Time
	Seats                             int
}

// List returns a person's watches, each with the rides it finds now.
func List(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, now time.Time) ([]Watch, error) {
	rows, err := pool.Query(ctx, `
		SELECT id, ST_Y(origin), ST_X(origin), origin_label,
		       ST_Y(destination), ST_X(destination), destination_label,
		       days, after_min, before_min, max_road_min, active
		  FROM ride_watches WHERE user_id = $1 ORDER BY created_at, id`, userID)
	if err != nil {
		return nil, fmt.Errorf("radar: listing: %w", err)
	}
	defer rows.Close()
	out := []Watch{}
	at := map[uuid.UUID]int{}
	for rows.Next() {
		w := Watch{Hits: []Hit{}}
		var lat, lon *float64
		var label *string
		if err := rows.Scan(&w.ID, &w.Origin.Lat, &w.Origin.Lon, &w.Origin.Label, &lat, &lon, &label,
			&w.Days, &w.AfterMin, &w.BeforeMin, &w.MaxRoadMin, &w.Active); err != nil {
			return nil, fmt.Errorf("radar: reading: %w", err)
		}
		if lat != nil && lon != nil && label != nil {
			w.Destination = &Point{Lat: *lat, Lon: *lon, Label: *label}
		}
		at[w.ID] = len(out)
		out = append(out, w)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("radar: listing: %w", err)
	}

	hits, err := pool.Query(ctx, matchSQL+` AND w.user_id = $2 ORDER BY o.depart_earliest, o.id LIMIT 50`, now, userID)
	if err != nil {
		return nil, fmt.Errorf("radar: matching: %w", err)
	}
	all, err := pgx.CollectRows(hits, pgx.RowToStructByPos[found])
	if err != nil {
		return nil, fmt.Errorf("radar: matching: %w", err)
	}
	for _, f := range all {
		if i, ok := at[f.Watch]; ok {
			out[i].Hits = append(out[i].Hits, Hit{
				OccurrenceID: f.Occurrence, OriginLabel: f.Origin, DestinationLabel: f.Destination,
				DestinationLat: f.Lat, DestinationLon: f.Lon, DepartAt: f.Departs, SeatsFree: f.Seats,
			})
		}
	}
	return out, nil
}

// Create keeps a new watch.
func Create(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, w Watch) (uuid.UUID, error) {
	if err := w.validate(); err != nil {
		return uuid.Nil, err
	}
	var lat, lon *float64
	var label *string
	if d := w.Destination; d != nil {
		lat, lon, label = &d.Lat, &d.Lon, &d.Label
	}
	if w.Days == nil {
		w.Days = []int16{}
	}
	var id uuid.UUID
	err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		// One person's watches are counted and added one at a time.
		if _, err := tx.Exec(ctx, `SELECT 1 FROM users WHERE id = $1 FOR UPDATE`, userID); err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM ride_watches WHERE user_id = $1`, userID).Scan(&n); err != nil {
			return err
		}
		if n >= MaxWatches {
			return ErrTooMany
		}
		return tx.QueryRow(ctx, `
			INSERT INTO ride_watches (user_id, origin, origin_label, destination, destination_label,
			                          days, after_min, before_min, max_road_min)
			VALUES ($1, ST_SetSRID(ST_MakePoint($2, $3), 4326), $4,
			        CASE WHEN $5::float8 IS NULL THEN NULL ELSE ST_SetSRID(ST_MakePoint($5, $6), 4326) END, $7,
			        $8, $9, $10, $11)
			RETURNING id`, userID, w.Origin.Lon, w.Origin.Lat, w.Origin.Label, lon, lat, label,
			w.Days, w.AfterMin, w.BeforeMin, w.MaxRoadMin).Scan(&id)
	})
	if errors.Is(err, ErrTooMany) {
		return uuid.Nil, ErrTooMany
	}
	if err != nil {
		return uuid.Nil, fmt.Errorf("radar: creating: %w", err)
	}
	return id, nil
}

// SetActive switches a watch on or off.
func SetActive(ctx context.Context, pool *pgxpool.Pool, userID, id uuid.UUID, active bool) error {
	tag, err := pool.Exec(ctx, `UPDATE ride_watches SET active = $3 WHERE id = $1 AND user_id = $2`, id, userID, active)
	return oneRow(tag.RowsAffected(), err)
}

// Delete forgets a watch.
func Delete(ctx context.Context, pool *pgxpool.Pool, userID, id uuid.UUID) error {
	tag, err := pool.Exec(ctx, `DELETE FROM ride_watches WHERE id = $1 AND user_id = $2`, id, userID)
	return oneRow(tag.RowsAffected(), err)
}

// Dismiss is «Όχι αυτή»: the watch does not offer that ride again.
func Dismiss(ctx context.Context, pool *pgxpool.Pool, userID, id, occurrenceID uuid.UUID, now time.Time) error {
	tag, err := pool.Exec(ctx, `
		INSERT INTO watch_hits (watch_id, occurrence_id, template_id, dismissed_at)
		SELECT w.id, o.id, o.template_id, $4 FROM ride_watches w, trip_occurrences o
		 WHERE w.id = $1 AND w.user_id = $2 AND o.id = $3
		ON CONFLICT (watch_id, occurrence_id) DO UPDATE SET dismissed_at = EXCLUDED.dismissed_at`,
		id, userID, occurrenceID, now)
	return oneRow(tag.RowsAffected(), err)
}

func oneRow(n int64, err error) error {
	if err != nil {
		return fmt.Errorf("radar: %w", err)
	}
	if n == 0 {
		return ErrNotFound
	}
	return nil
}

// Notify tells whoever was looking for this departure. A route that repeats is
// announced once a week to each watch, not once for every day it was planned.
func Notify(ctx context.Context, pool *pgxpool.Pool, occurrenceID uuid.UUID, now time.Time) error {
	rows, err := pool.Query(ctx, matchSQL+` AND o.id = $2`, now, occurrenceID)
	if err != nil {
		return fmt.Errorf("radar: matching a departure: %w", err)
	}
	all, err := pgx.CollectRows(rows, pgx.RowToStructByPos[found])
	if err != nil {
		return fmt.Errorf("radar: matching a departure: %w", err)
	}
	for _, f := range all {
		err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
			// Two wakes for two days of one route must not both find it quiet.
			if _, err := tx.Exec(ctx, `SELECT 1 FROM ride_watches WHERE id = $1 FOR UPDATE`, f.Watch); err != nil {
				return err
			}
			tag, err := tx.Exec(ctx, `
				INSERT INTO watch_hits (watch_id, occurrence_id, template_id, notified_at)
				SELECT $1, $2, $3, $4
				 WHERE NOT EXISTS (SELECT 1 FROM watch_hits
				                    WHERE watch_id = $1 AND template_id = $3 AND notified_at > $5)
				ON CONFLICT DO NOTHING`, f.Watch, f.Occurrence, f.Template, now, now.Add(-quiet))
			if err != nil || tag.RowsAffected() == 0 {
				return err
			}
			msg, err := notices.Watch(f.User, f.Watch, f.Occurrence)
			if err != nil {
				return err
			}
			return outbox.Enqueue(ctx, tx, msg, now)
		})
		if err != nil {
			return fmt.Errorf("radar: telling a watch: %w", err)
		}
	}
	return nil
}
