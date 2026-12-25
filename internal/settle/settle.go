// Package settle works out the bill when a ride has happened.
//
// The price agreed at booking is a ceiling (domain.SuggestedPrice). On arrival
// each stretch of road is shared among whoever was aboard for it, the driver
// counting one share, so the driver never comes out ahead. Nobody pays more than
// their ceiling. Nothing here enforces payment: the app shows the figure.
package settle

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"slices"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/domain"
	"carpool/internal/geo"
	"carpool/internal/tolls"
)

// stepCents is the half euro the fuel is floored to, as the ceiling is.
const stepCents = 50

// Rider is one booking placed along the driver's road.
type Rider struct {
	From, To   float64 // metres from the start of the route
	Seats      int
	CentsPerM  float64 // what this car costs per metre, as the driver asks it
	CapCents   int     // the ceiling agreed per seat
	TollsWaive bool    // the driver asks for nothing at all
}

// Bill is one booking's figures, per seat.
type Bill struct {
	FuelCents int `json:"fuel_cents"`
	TollCents int `json:"toll_cents"`
	CapCents  int `json:"cap_cents"`
	// SplitCents is the share of the trip before the ceiling: what "give what
	// you want" shows.
	SplitCents int `json:"split_cents"`
	FinalCents int `json:"final_cents"`
	// Passengers is how many seats were paid for on this trip.
	Passengers int `json:"passengers"`
}

// Split shares the road and its tolls among riders.
func Split(riders []Rider, gates []tolls.Gate) ([]Bill, error) {
	seats := 0
	var cuts []float64
	var seated []tolls.Rider
	for i, r := range riders {
		if r.Seats < 1 || r.To < r.From {
			return nil, fmt.Errorf("settle: rider %d is not a stretch of road", i)
		}
		seats += r.Seats
		cuts = append(cuts, r.From, r.To)
		for k := range r.Seats {
			seated = append(seated, tolls.Rider{ID: strconv.Itoa(i) + "." + strconv.Itoa(k), FromMetres: r.From, ToMetres: r.To})
		}
	}
	tollShares, err := tolls.Split(gates, seated)
	if err != nil {
		return nil, fmt.Errorf("settle: splitting tolls: %w", err)
	}
	slices.Sort(cuts)
	cuts = slices.Compact(cuts)

	fuel := make([]float64, len(riders))
	for c := 1; c < len(cuts); c++ {
		from, to := cuts[c-1], cuts[c]
		aboard := 0
		for _, r := range riders {
			if r.From <= from && to <= r.To {
				aboard += r.Seats
			}
		}
		for i, r := range riders {
			if r.From <= from && to <= r.To {
				fuel[i] += (to - from) * r.CentsPerM / float64(aboard+1)
			}
		}
	}

	bills := make([]Bill, len(riders))
	for i, r := range riders {
		// Whole cents first, then down to the step: see domain.suggest.
		f := int(math.Round(fuel[i])) / stepCents * stepCents
		toll := tollShares.Riders[strconv.Itoa(i)+".0"]
		for k := 1; k < r.Seats; k++ {
			toll = min(toll, tollShares.Riders[strconv.Itoa(i)+"."+strconv.Itoa(k)])
		}
		if r.TollsWaive {
			toll = 0
		}
		bills[i] = Bill{
			FuelCents: f, TollCents: toll, CapCents: r.CapCents, SplitCents: f + toll,
			FinalCents: min(f+toll, r.CapCents), Passengers: seats,
		}
	}
	return bills, nil
}

// Occurrence writes final_price_eur on every booking of the occurrence that
// travelled. It runs inside the confirmation's transaction, which holds the
// occurrence, and gives the same figures however often it runs.
func Occurrence(set *tolls.Dataset) func(context.Context, pgx.Tx, uuid.UUID) error {
	return func(ctx context.Context, tx pgx.Tx, occurrenceID uuid.UUID) error {
		var encoded *string
		if err := tx.QueryRow(ctx,
			`SELECT ST_AsEncodedPolyline(route_geom, 6) FROM trip_occurrences WHERE id = $1`,
			occurrenceID).Scan(&encoded); err != nil {
			return fmt.Errorf("settle: loading the route: %w", err)
		}
		var route []geo.Point
		if encoded != nil {
			if decoded, err := geo.DecodePolylinePrecision(*encoded, 6); err == nil && len(decoded) >= 2 {
				route = decoded
			}
		}

		rows, err := tx.Query(ctx, `
			SELECT id, seats, round(price_eur * 100)::int, pricing_basis,
			       ST_X(pickup_point), ST_Y(pickup_point), ST_X(dropoff_point), ST_Y(dropoff_point)
			  FROM bookings
			 WHERE occurrence_id = $1 AND status IN ('confirmed','completed')
			 ORDER BY created_at, id`, occurrenceID)
		if err != nil {
			return fmt.Errorf("settle: loading bookings: %w", err)
		}
		var ids []uuid.UUID
		var riders []Rider
		for rows.Next() {
			var id uuid.UUID
			var r Rider
			var raw []byte
			var pickup, dropoff geo.Point
			if err := rows.Scan(&id, &r.Seats, &r.CapCents, &raw,
				&pickup.Lon, &pickup.Lat, &dropoff.Lon, &dropoff.Lat); err != nil {
				rows.Close()
				return fmt.Errorf("settle: scanning a booking: %w", err)
			}
			var basis domain.Basis
			if raw != nil {
				if err := json.Unmarshal(raw, &basis); err != nil {
					rows.Close()
					return fmt.Errorf("settle: reading a receipt: %w", err)
				}
			}
			if basis.TripKm > 0 && basis.TripKm > basis.FreeBelowKm {
				share := basis.ContributionShare
				if share <= 0 || share > 1 {
					share = 1
				}
				r.CentsPerM = basis.CostEUR * 100 * share / (basis.TripKm * 1000)
			}
			r.TollsWaive = basis.Mode == string(domain.PricingFree)
			// A booking that cannot be placed counts as aboard from the start
			// for its own distance.
			r.From, r.To = 0, basis.TripKm*1000
			if route != nil {
				if from, to, err := tolls.Segment(route, pickup, dropoff); err == nil && to >= from {
					r.From, r.To = from, to
				}
			}
			ids = append(ids, id)
			riders = append(riders, r)
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return fmt.Errorf("settle: reading bookings: %w", err)
		}
		if len(riders) == 0 {
			return nil
		}

		var gates []tolls.Gate
		if set != nil && route != nil {
			if g, priced := set.Match(route).Gates(tolls.Car); priced {
				gates = g
			}
		}
		bills, err := Split(riders, gates)
		if err != nil {
			return err
		}
		for i, b := range bills {
			raw, err := json.Marshal(b)
			if err != nil {
				return fmt.Errorf("settle: encoding a bill: %w", err)
			}
			if _, err := tx.Exec(ctx,
				`UPDATE bookings SET final_price_eur = $2::numeric / 100, final_breakdown = $3 WHERE id = $1`,
				ids[i], b.FinalCents, raw); err != nil {
				return fmt.Errorf("settle: recording a bill: %w", err)
			}
		}
		return nil
	}
}
