package store

import (
	"context"
	"errors"
	"fmt"
	"math"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/places"
)

// pointReachM is how near a stop or a route's end has to be to count as at a
// meeting point.
const pointReachM = 200

// NearestMeetingPoint is the meeting point closest to a place, among the
// harvested and the curated ones, without those a moderator has hidden.
func NearestMeetingPoint(ctx context.Context, pool *pgxpool.Pool, lat, lon float64) (places.MeetingPoint, bool, error) {
	edited, hidden, err := editedPoints(ctx, pool)
	if err != nil {
		return places.MeetingPoint{}, false, err
	}
	var best places.MeetingPoint
	found, bestD := false, math.Inf(1)
	try := func(p places.MeetingPoint) {
		// Flat arithmetic is enough to order points a few kilometres apart.
		dx := (p.Lon - lon) * math.Cos(lat*math.Pi/180)
		if d := dx*dx + (p.Lat-lat)*(p.Lat-lat); d < bestD {
			best, bestD, found = p, d, true
		}
	}
	for _, p := range places.AllPoints() {
		if _, ok := edited[p.ID]; !ok && !hidden[p.ID] {
			try(p)
		}
	}
	for _, p := range edited {
		try(p)
	}
	return best, found, nil
}

// MeetingPointByID finds one point that is still offered.
func MeetingPointByID(ctx context.Context, pool *pgxpool.Pool, id string) (places.MeetingPoint, bool, error) {
	edited, hidden, err := editedPoints(ctx, pool)
	if err != nil || hidden[id] {
		return places.MeetingPoint{}, false, err
	}
	if p, ok := edited[id]; ok {
		return p, true, nil
	}
	for _, p := range places.AllPoints() {
		if p.ID == id {
			return p, true, nil
		}
	}
	return places.MeetingPoint{}, false, nil
}

// editedPoints are the overrides: those with a position of their own, and those
// hidden.
func editedPoints(ctx context.Context, pool *pgxpool.Pool) (map[string]places.MeetingPoint, map[string]bool, error) {
	rows, err := pool.Query(ctx, `
		SELECT target_id, place_id, action, coalesce(name,''), coalesce(kind,''), ST_X(point), ST_Y(point)
		  FROM meeting_point_overrides`)
	if err != nil {
		return nil, nil, fmt.Errorf("store: reading meeting point overrides: %w", err)
	}
	defer rows.Close()
	edited, hidden := map[string]places.MeetingPoint{}, map[string]bool{}
	for rows.Next() {
		var p places.MeetingPoint
		var action string
		var lon, lat *float64
		if err := rows.Scan(&p.ID, &p.PlaceID, &action, &p.Name, &p.Kind, &lon, &lat); err != nil {
			return nil, nil, fmt.Errorf("store: scanning a meeting point override: %w", err)
		}
		switch {
		case action == "hide":
			hidden[p.ID] = true
		case lon != nil && lat != nil:
			p.Lon, p.Lat = *lon, *lat
			edited[p.ID] = p
		}
	}
	return edited, hidden, rows.Err()
}

// ErrNotAtPoint means the person has no seat or route at that meeting point.
var ErrNotAtPoint = errors.New("store: nothing of theirs is at that point")

// SaveMeetingPointPhoto stores the point's photo if it has none. Only somebody
// with a seat there, either side of it, or a route starting or ending there.
func SaveMeetingPointPhoto(ctx context.Context, pool *pgxpool.Pool, p places.MeetingPoint, userID any,
	data []byte, contentType string, sum []byte,
) error {
	var there bool
	err := pool.QueryRow(ctx, `
		WITH at AS (SELECT ST_SetSRID(ST_MakePoint($2, $3), 4326)::geography AS g)
		SELECT EXISTS (
		         SELECT 1 FROM bookings b
		           JOIN trip_occurrences o ON o.id = b.occurrence_id
		           JOIN route_templates t ON t.id = o.template_id, at
		          WHERE (b.passenger_id = $1 OR t.driver_id = $1)
		            AND b.status IN ('confirmed','completed')
		            AND (ST_DWithin(b.pickup_point::geography, at.g, $4)
		              OR ST_DWithin(b.dropoff_point::geography, at.g, $4)))
		    OR EXISTS (
		         SELECT 1 FROM route_templates t, at
		          WHERE t.driver_id = $1 AND t.active
		            AND (ST_DWithin(t.origin::geography, at.g, $4)
		              OR ST_DWithin(t.destination::geography, at.g, $4)))`,
		userID, p.Lon, p.Lat, pointReachM).Scan(&there)
	if errors.Is(err, pgx.ErrNoRows) || err == nil && !there {
		return ErrNotAtPoint
	}
	if err != nil {
		return fmt.Errorf("store: checking who is at the point: %w", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO meeting_point_photos (point_id, by_user, data, content_type, sha256)
		VALUES ($1, $2, $3, $4, $5) ON CONFLICT (point_id) DO NOTHING`,
		p.ID, userID, data, contentType, sum); err != nil {
		return fmt.Errorf("store: saving the photo: %w", err)
	}
	return nil
}

// MeetingPointPhotoSums returns the hash of the photo of each of those points
// that has one.
func MeetingPointPhotoSums(ctx context.Context, pool *pgxpool.Pool, ids []string) (map[string][]byte, error) {
	rows, err := pool.Query(ctx, `SELECT point_id, sha256 FROM meeting_point_photos WHERE point_id = ANY($1)`, ids)
	if err != nil {
		return nil, fmt.Errorf("store: reading point photos: %w", err)
	}
	defer rows.Close()
	out := map[string][]byte{}
	for rows.Next() {
		var id string
		var sum []byte
		if err := rows.Scan(&id, &sum); err != nil {
			return nil, fmt.Errorf("store: reading a point photo: %w", err)
		}
		out[id] = sum
	}
	return out, rows.Err()
}
