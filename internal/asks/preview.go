package asks

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"

	"carpool/internal/domain"
	"carpool/internal/geo"
	"carpool/internal/match"
)

// Search is a journey nobody has asked for yet.
type Search struct {
	PassengerID   uuid.UUID
	Origin        geo.Point
	Destination   geo.Point
	WindowStart   time.Time
	WindowEnd     time.Time
	Seats         int
	Luggage       domain.Luggage
	LuggageCount  int
	Pet           bool
	LatestArrival *time.Time
	Visibility    *domain.Visibility
	Budget        *float64 // most per seat: nil anything, 0 free only
}

// Option is one car that could take a Search. It names nobody: who drives is
// told when somebody is asked.
type Option struct {
	OccurrenceID  uuid.UUID
	DepartAt      time.Time // when the car reaches the pickup
	ArriveAt      time.Time
	MaxPriceEUR   float64 // the most this seat costs; 0 is free
	Fits          bool    // false: the luggage does not go in
	RatingAverage *float64
	RatingCount   int

	// misses is how many «καλύτερα» answers this driver differs on.
	misses int
}

// previewLimit is how many cars a passenger is shown.
const previewLimit = 5

// Preview runs the matcher's two stages for a search without asking anybody,
// so the list cannot offer a car the dispatcher would then skip. A car that
// only fails on luggage is listed with Fits false.
func (s *Service) Preview(ctx context.Context, in Search) ([]Option, error) {
	km, err := s.distanceKm(ctx, in.Origin, in.Destination)
	if err != nil {
		return nil, err
	}
	req := request{
		PassengerID: in.PassengerID, Origin: in.Origin, Destination: in.Destination,
		WindowStart: in.WindowStart, WindowEnd: in.WindowEnd, Seats: in.Seats,
		Luggage: in.Luggage, LuggageCount: in.LuggageCount, RequestKm: km,
		Pet: in.Pet, LatestArrival: in.LatestArrival, Visibility: in.Visibility,
		Budget: in.Budget,
	}
	out := []Option{}
	seen := map[uuid.UUID]bool{}
	fits := []bool{true}
	if in.Luggage != "" && in.Luggage != domain.LuggageNone {
		fits = append(fits, false)
	}
	for _, fit := range fits {
		r := req
		if !fit {
			r.Luggage, r.LuggageCount = domain.LuggageNone, 0
		}
		candidates, err := match.Gross(ctx, s.pool, s.grossQuery(r))
		if err != nil {
			return nil, err
		}
		misses, err := s.mismatches(ctx, r.PassengerID, candidates)
		if err != nil {
			return nil, err
		}
		for _, c := range candidates {
			if seen[c.OccurrenceID] || len(out) >= previewLimit {
				continue
			}
			o := Option{OccurrenceID: c.OccurrenceID, Fits: fit, misses: misses[c.DriverID]}
			var delay time.Duration
			if s.router != nil {
				insertion, cents, _, err := s.evaluate(ctx, c, r)
				if errors.Is(err, match.ErrPartyCapReached) || errors.Is(err, geo.ErrNoRoute) ||
					errors.Is(err, match.ErrNoViableInsertion) || errors.Is(err, errOverBudget) || errors.Is(err, errLate) {
					continue
				}
				if err != nil {
					return nil, err
				}
				delay, o.MaxPriceEUR = delayAtDropoff(insertion), float64(cents)/100
			}
			var departs time.Time
			if err := s.pool.QueryRow(ctx, `
				SELECT o.depart_earliest, ratings.avg, ratings.n
				FROM trip_occurrences o
				JOIN route_templates t ON t.id = o.template_id
				CROSS JOIN LATERAL (
					SELECT round(avg(stars)::numeric, 2)::float8 AS avg, count(*) AS n
					  FROM visible_ratings WHERE ratee_id = t.driver_id
				) ratings
				WHERE o.id = $1`, c.OccurrenceID).Scan(&departs, &o.RatingAverage, &o.RatingCount); err != nil {
				return nil, fmt.Errorf("asks: reading a car: %w", err)
			}
			along := func(f float64) time.Time {
				return departs.Add(time.Duration(f * float64(c.RouteMin) * float64(time.Minute)))
			}
			o.DepartAt = along(c.FractionOrigin).Round(time.Minute)
			o.ArriveAt = along(c.FractionDest).Add(delay).Round(time.Minute)
			seen[c.OccurrenceID] = true
			out = append(out, o)
		}
	}
	// Cars that fit first, each group in the order they get there.
	slices.SortStableFunc(out, func(a, b Option) int {
		if a.Fits != b.Fits {
			if a.Fits {
				return -1
			}
			return 1
		}
		return cmp.Or(a.misses-b.misses, a.ArriveAt.Compare(b.ArriveAt))
	})
	return out, nil
}

func (s *Service) distanceKm(ctx context.Context, a, b geo.Point) (float64, error) {
	var km float64
	err := s.pool.QueryRow(ctx, `
		SELECT ST_Distance(ST_SetSRID(ST_MakePoint($1, $2), 4326)::geography,
		                   ST_SetSRID(ST_MakePoint($3, $4), 4326)::geography) / 1000`,
		a.Lon, a.Lat, b.Lon, b.Lat).Scan(&km)
	if err != nil {
		return 0, fmt.Errorf("asks: measuring the search: %w", err)
	}
	return km, nil
}
