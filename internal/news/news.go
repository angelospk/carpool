// Package news is what happened to somebody, read from the rows it happened to.
// Nothing is kept for it: an item is gone when what it is about is.
package news

import (
	"context"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/radar"
	"carpool/internal/store"
)

// window is how far back the list goes.
const window = 14 * 24 * time.Hour

// Item is one line. Which fields are set depends on Kind: ask, ask_expired,
// auto_yes, auto_no, watch, arrived, cancelled, review.
type Item struct {
	Kind string `json:"kind"`
	// ID is what a tap opens: the ask, or the departure.
	ID uuid.UUID `json:"id"`
	// At places the line in its day. A review has none, so that it does not
	// say which ride it was about.
	At       *time.Time `json:"at"`
	Name     string     `json:"name,omitempty"`
	Place    string     `json:"place,omitempty"`
	DepartAt *time.Time `json:"depart_at,omitempty"`
	Until    *time.Time `json:"until,omitempty"`
	Tags     []string   `json:"tags,omitempty"`
}

func firstName(name string) string {
	if f := strings.Fields(name); len(f) > 0 {
		return f[0]
	}
	return name
}

// List returns what waits on the person first, then the rest, newest first.
func List(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, now time.Time) ([]Item, error) {
	asks, err := store.PendingAsks(ctx, pool, userID, now)
	if err != nil {
		return nil, err
	}
	out := []Item{}
	for _, a := range asks {
		at, depart, until := now, a.DepartEarliest, a.ExpiresAt
		out = append(out, Item{Kind: "ask", ID: a.ID, At: &at, Name: firstName(a.PassengerName),
			DepartAt: &depart, Until: &until})
	}

	watches, err := radar.List(ctx, pool, userID, now)
	if err != nil {
		return nil, err
	}
	seen := map[uuid.UUID]bool{}
	for _, w := range watches {
		// One line for each watch: the radar screen has the rest.
		if len(w.Hits) == 0 || seen[w.Hits[0].OccurrenceID] {
			continue
		}
		h := w.Hits[0]
		seen[h.OccurrenceID] = true
		at, depart := now, h.DepartAt
		out = append(out, Item{Kind: "watch", ID: h.OccurrenceID, At: &at, Place: h.DestinationLabel, DepartAt: &depart})
	}

	// kind, id, at, name, place, depart
	rows, err := pool.Query(ctx, `
		SELECT 'ask_expired', a.id, a.expires_at, u.name, '', o.depart_earliest
		  FROM asks a
		  JOIN ride_requests r ON r.id = a.request_id
		  JOIN users u ON u.id = r.passenger_id
		  JOIN trip_occurrences o ON o.id = a.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id
		 WHERE t.driver_id = $1 AND a.offered_by = 'matcher'
		   AND (a.status = 'expired' OR (a.status = 'pending' AND a.expires_at <= $2))
		   AND a.expires_at > $3
		UNION ALL
		SELECT 'auto_' || ra.action, CASE WHEN ra.action = 'yes' THEN o.id ELSE a.id END,
		       ra.answered_at, u.name, '', o.depart_earliest
		  FROM ask_rule_answers ra
		  JOIN asks a ON a.id = ra.ask_id
		  JOIN ride_requests r ON r.id = a.request_id
		  JOIN users u ON u.id = r.passenger_id
		  JOIN trip_occurrences o ON o.id = a.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id
		 WHERE t.driver_id = $1 AND ra.answered_at > $3
		UNION ALL
		SELECT 'cancelled', o.id, b.updated_at, '', coalesce(t.destination_label, ''), o.depart_earliest
		  FROM bookings b
		  JOIN trip_occurrences o ON o.id = b.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id
		 WHERE b.passenger_id = $1 AND b.status = 'cancelled_by_driver' AND b.updated_at > $3
		UNION ALL
		-- An arrival still waiting for the caller to say how it went.
		SELECT 'arrived', o.id, o.depart_earliest + o.route_min * interval '1 minute', '',
		       coalesce(t.destination_label, ''), o.depart_earliest
		  FROM trip_occurrences o
		  JOIN route_templates t ON t.id = o.template_id
		 WHERE o.depart_earliest > $3
		   AND EXISTS (SELECT 1 FROM bookings b
		                WHERE b.occurrence_id = o.id AND b.status = 'completed'
		                  AND (b.passenger_id = $1 OR t.driver_id = $1)
		                  AND NOT EXISTS (SELECT 1 FROM ratings x WHERE x.booking_id = b.id AND x.rater_id = $1))`,
		userID, now, now.Add(-window))
	if err != nil {
		return nil, fmt.Errorf("news: reading: %w", err)
	}
	past, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Item, error) {
		var i Item
		var at, depart time.Time
		if err := row.Scan(&i.Kind, &i.ID, &at, &i.Name, &i.Place, &depart); err != nil {
			return Item{}, err
		}
		i.At, i.DepartAt, i.Name = &at, &depart, firstName(i.Name)
		return i, nil
	})
	if err != nil {
		return nil, fmt.Errorf("news: reading: %w", err)
	}
	slices.SortStableFunc(past, func(a, b Item) int { return b.At.Compare(*a.At) })
	out = append(out, past...)

	rows, err = pool.Query(ctx, `
		SELECT booking_id, tags FROM visible_ratings
		 WHERE ratee_id = $1 AND created_at > $2 AND cardinality(tags) > 0
		 ORDER BY md5(booking_id::text) LIMIT 3`, userID, now.Add(-window))
	if err != nil {
		return nil, fmt.Errorf("news: reviews: %w", err)
	}
	reviews, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Item, error) {
		i := Item{Kind: "review"}
		// The booking is not handed on: it would name the ride.
		var booking uuid.UUID
		err := row.Scan(&booking, &i.Tags)
		return i, err
	})
	if err != nil {
		return nil, fmt.Errorf("news: reviews: %w", err)
	}
	return append(out, reviews...), nil
}
