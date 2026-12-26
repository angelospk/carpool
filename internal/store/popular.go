package store

import (
	"context"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// PopularPlace is one sign on the home screen: a place reached by real routes
// from around the caller.
type PopularPlace struct {
	Label    string
	Lat, Lon float64
	Km       int
	// Rides is how many rides were completed in the last thirty days, either
	// way. Nil under three different people: a smaller number says who travels.
	Rides *int
}

const (
	popularRadiusM   = 15000
	popularMinPeople = 3
)

// PopularPlaces lists up to three destinations of public routes that start
// near (lat, lon), the busiest first. A sign is shown to anybody, so a place
// needs routes from three different drivers (a label may be one person's
// address), and group routes are never counted or named.
func PopularPlaces(ctx context.Context, pool *pgxpool.Pool, lat, lon float64, now time.Time) ([]PopularPlace, error) {
	rows, err := pool.Query(ctx, `
WITH here AS (SELECT ST_SetSRID(ST_MakePoint($2, $1), 4326)::geography AS g),
dest AS (
	SELECT t.destination_label AS label,
	       avg(ST_Y(t.destination)) AS lat, avg(ST_X(t.destination)) AS lon,
	       round(avg(t.route_km))::int AS km,
	       ST_SetSRID(ST_MakePoint(avg(ST_X(t.destination)), avg(ST_Y(t.destination))), 4326)::geography AS g
	  FROM route_templates t, here
	 WHERE t.group_id IS NULL AND listed_openly(t.driver_id, t.visibility, true)
	   AND ST_DWithin(t.origin::geography, here.g, $3)
	   AND NOT ST_DWithin(t.destination::geography, here.g, $3)
	   AND (t.active OR EXISTS (
	         SELECT 1 FROM trip_occurrences o JOIN bookings b ON b.occurrence_id = o.id
	          WHERE o.template_id = t.id AND b.status = 'completed'))
	 GROUP BY t.destination_label
	HAVING count(DISTINCT t.driver_id) >= $5
),
done AS (
	SELECT d.label, o.id AS occurrence_id, t.driver_id, b.passenger_id
	  FROM dest d
	  CROSS JOIN here
	  JOIN route_templates t ON t.group_id IS NULL
	   AND listed_openly(t.driver_id, t.visibility, true) AND (
	         (ST_DWithin(t.origin::geography, here.g, $3) AND ST_DWithin(t.destination::geography, d.g, $3))
	      OR (ST_DWithin(t.origin::geography, d.g, $3) AND ST_DWithin(t.destination::geography, here.g, $3)))
	  JOIN trip_occurrences o ON o.template_id = t.id
	  JOIN bookings b ON b.occurrence_id = o.id AND b.status = 'completed'
	 WHERE o.depart_earliest > $4::timestamptz - interval '30 days' AND o.depart_earliest <= $4
	   -- One private passenger keeps the whole ride out, as on the live map.
	   AND NOT EXISTS (
	       SELECT 1 FROM bookings pb LEFT JOIN ride_requests rr ON rr.id = pb.request_id
	        WHERE pb.occurrence_id = o.id AND pb.status = 'completed'
	          AND NOT listed_openly(pb.passenger_id, rr.visibility, false))
),
people AS (
	SELECT label, count(*) AS n FROM (
		SELECT label, driver_id AS person FROM done
		UNION SELECT label, passenger_id FROM done) p
	 GROUP BY label
)
SELECT d.label, d.lat, d.lon, d.km,
       CASE WHEN COALESCE(p.n, 0) >= $5
            THEN (SELECT count(DISTINCT occurrence_id)::int FROM done WHERE done.label = d.label)
       END AS rides
  FROM dest d LEFT JOIN people p USING (label)
 ORDER BY rides DESC NULLS LAST, d.km, d.label
 LIMIT 3`, lat, lon, popularRadiusM, now, popularMinPeople)
	if err != nil {
		return nil, fmt.Errorf("store: popular places: %w", err)
	}
	defer rows.Close()

	places := []PopularPlace{}
	for rows.Next() {
		var p PopularPlace
		if err := rows.Scan(&p.Label, &p.Lat, &p.Lon, &p.Km, &p.Rides); err != nil {
			return nil, fmt.Errorf("store: popular places: %w", err)
		}
		places = append(places, p)
	}
	return places, rows.Err()
}
