package asks

import (
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"

	"carpool/internal/geo"
	"carpool/internal/match"
)

// delayAtDropoff is how much later than on the driver's own road a passenger
// gets out: the driving off it and every stop before theirs, not their own.
func delayAtDropoff(ins match.Insertion) time.Duration {
	return max(0, time.Duration(ins.TotalDetourMin*float64(time.Minute))-match.StopDwell)
}

// inTime reports whether the car, with its stops, still puts the passenger at
// dest by latest. The gross filter asks the same of the road alone.
func (s *Service) inTime(
	ctx context.Context, occurrenceID uuid.UUID, dest geo.Point, latest *time.Time, delay time.Duration,
) (bool, error) {
	if latest == nil {
		return true, nil
	}
	var ok bool
	err := s.pool.QueryRow(ctx, `
		SELECT depart_earliest
		       + ST_LineLocatePoint(route_geom, ST_ClosestPoint(route_geom, ST_SetSRID(ST_MakePoint($2, $3), 4326)))
		         * route_min * interval '1 minute'
		       + make_interval(secs => $4) <= $5
		  FROM trip_occurrences WHERE id = $1`,
		occurrenceID, dest.Lon, dest.Lat, delay.Seconds(), *latest).Scan(&ok)
	if err != nil {
		return false, fmt.Errorf("asks: reading the arrival: %w", err)
	}
	return ok, nil
}

// mismatches counts, per driver, the «καλύτερα» answers of the passenger that
// the driver answered differently. Those cars are listed and asked later, never
// hidden; "must" answers are ride_allowed's job.
func (s *Service) mismatches(ctx context.Context, passenger uuid.UUID, candidates []match.Candidate) (map[uuid.UUID]int, error) {
	drivers := make([]uuid.UUID, len(candidates))
	for i, c := range candidates {
		drivers[i] = c.DriverID
	}
	rows, err := s.pool.Query(ctx, `
		SELECT theirs.user_id, count(*)
		  FROM travel_prefs mine
		  JOIN travel_prefs theirs ON theirs.topic = mine.topic AND theirs.user_id = ANY($2)
		 WHERE mine.user_id = $1 AND NOT mine.must AND mine.value <> theirs.value
		   AND NOT (mine.topic = 'ac' AND 1 IN (mine.value, theirs.value))
		 GROUP BY theirs.user_id`, passenger, drivers)
	if err != nil {
		return nil, fmt.Errorf("asks: reading preferences: %w", err)
	}
	defer rows.Close()
	out := map[uuid.UUID]int{}
	for rows.Next() {
		var driver uuid.UUID
		var n int
		if err := rows.Scan(&driver, &n); err != nil {
			return nil, fmt.Errorf("asks: reading preferences: %w", err)
		}
		out[driver] = n
	}
	return out, rows.Err()
}
