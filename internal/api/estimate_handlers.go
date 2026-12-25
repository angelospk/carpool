package api

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	"sync"

	"carpool/internal/domain"
	"carpool/internal/geo"
	"carpool/internal/store"
	"carpool/internal/tolls"
	"carpool/internal/vehicles"
)

// typicalSeats is what a route usually offers, and so what an estimate divides
// by once the driver is added.
//
// It is the publication default rather than a measurement, which is the honest
// limit of it: with a few dozen routes there is no median worth taking, and a
// figure derived from six of them would look more principled than it is. Worth
// revisiting against real occurrences when there are enough to have a middle.
const typicalSeats = 3

// tollDataset is the shipped toll network, read once. Nil when it failed to
// load, which costs the estimate its toll component and nothing else, as it
// does for a real ask.
var tollDataset = sync.OnceValue(func() *tolls.Dataset {
	set, err := tolls.Load()
	if err != nil {
		return nil
	}
	return set
})

// tollShareOf is one seat's part of the barriers on a routed trip, from the
// same plaza matching a real ask uses, split among the whole car for the whole
// way: the driver and every seat aboard at every barrier.
//
// Floored per barrier, so the odd cents never push the estimate above what the
// split would charge. Zero for geometry that cannot be read or a crossed
// station with no price, rather than an error: an estimate without its toll
// beats no estimate.
func tollShareOf(encoded string, car int) int {
	set := tollDataset()
	if set == nil || car <= 0 {
		return 0
	}
	route, err := geo.DecodePolylinePrecision(encoded, 6)
	if err != nil || len(route) < 2 {
		return 0
	}
	gates, priced := set.Match(route).Gates(tolls.Car)
	if !priced {
		return 0
	}
	total := 0
	for _, g := range gates {
		total += g.Cents / car
	}
	return total
}

// handleEstimate answers "roughly what will this cost", before any driver has
// seen the trip.
//
// A POST rather than a GET, on Codex's advice and for a reason worth keeping:
// exact origin and destination coordinates in a query string end up in proxy
// logs, in analytics and in browser history, and a pair of coordinates is where
// somebody lives and where they go. In a body they end up in none of those.
//
// Nothing is stored. No request, no occurrence, no estimate row: nobody has
// agreed to anything, and a stored figure invites somebody to argue the real
// price against a guess the app made before it knew whose car it was.
func (d Deps) handleEstimate(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}

	var body struct {
		OriginLon      float64 `json:"origin_lon"`
		OriginLat      float64 `json:"origin_lat"`
		DestinationLon float64 `json:"destination_lon"`
		DestinationLat float64 `json:"destination_lat"`
		// MyCar prices the trip in the caller's own car instead of a typical
		// one: what the price screen tells a driver.
		MyCar bool `json:"my_car"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}

	origin := geo.Point{Lon: body.OriginLon, Lat: body.OriginLat}
	destination := geo.Point{Lon: body.DestinationLon, Lat: body.DestinationLat}

	// Both ends in the country, the same rule a real request answers to, so a
	// trip the app would refuse is not quoted a price first. Both, not just the
	// pickup: quoting somebody 30 € for Θεσσαλονίκη → Σόφια and then refusing
	// the request is worse than refusing it once.
	region, err := store.RegionAt(r.Context(), d.Pool, origin.Lon, origin.Lat)
	if err == nil {
		_, err = store.RegionAt(r.Context(), d.Pool, destination.Lon, destination.Lat)
	}
	if errors.Is(err, store.ErrOutsideGreece) {
		writeError(w, http.StatusBadRequest, "outside_country",
			"that trip leaves Greece, which is as far as this app goes")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not locate the trip")
		return
	}

	ctx, cancel := contextWithRoutingDeadline(r)
	defer cancel()

	route, err := d.Router.Route(ctx, []geo.Point{origin, destination})
	if errors.Is(err, geo.ErrSeaCrossingOnly) {
		writeError(w, http.StatusBadRequest, "sea_crossing",
			"that journey is a ferry crossing, so there is no drive to share")
		return
	}
	if errors.Is(err, geo.ErrNoSegment) {
		// Outside what the routing extract covers. Said as a 400 because it is
		// about the places asked for, and quoting a number OSRM invented by
		// snapping hundreds of kilometres is the alternative.
		writeError(w, http.StatusBadRequest, "outside_service_area",
			"one of those places is outside the area this app can route yet")
		return
	}
	if err != nil {
		writeError(w, http.StatusBadGateway, "routing_failed",
			"could not compute a driving route between those points")
		return
	}

	// Both pump prices, because the estimate blends them: the driver is unknown,
	// so asking the passenger to reason about petrol against diesel is asking
	// the wrong person about a car that does not exist.
	petrol, err := store.FuelPriceAt(r.Context(), d.Pool, origin.Lon, origin.Lat, vehicles.Petrol)
	if err != nil {
		writeError(w, http.StatusServiceUnavailable, "no_estimate",
			"no fuel price is on record, so there is nothing to estimate from")
		return
	}
	diesel, err := store.FuelPriceAt(r.Context(), d.Pool, origin.Lon, origin.Lat, vehicles.Diesel)
	if err != nil {
		writeError(w, http.StatusServiceUnavailable, "no_estimate",
			"no fuel price is on record, so there is nothing to estimate from")
		return
	}

	typical, err := vehicles.TypicalCar()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read the vehicle data")
		return
	}
	costPerKm, err := typical.CostPerKmEUR(petrol.PriceEUR, diesel.PriceEUR)
	if err != nil {
		writeError(w, http.StatusServiceUnavailable, "no_estimate",
			"nothing to estimate from")
		return
	}
	// How far up the figure could go with a thirsty car. Not a lower bound as
	// well: the thriftiest real car is five times cheaper than the ceiling, and
	// a range that wide reads as "nobody knows".
	dearest, err := vehicles.DearestCostPerKmEUR(petrol.PriceEUR, diesel.PriceEUR)
	if err != nil {
		writeError(w, http.StatusServiceUnavailable, "no_estimate",
			"nothing to estimate from")
		return
	}

	if body.MyCar {
		var consumption, wear float64
		var fuel string
		err := d.Pool.QueryRow(r.Context(), `
			SELECT v.consumption_l_100km::float8, v.fuel, p.wear_factor::float8
			  FROM vehicles v JOIN driver_profiles p ON p.user_id = v.owner_id
			 WHERE v.owner_id = $1 AND v.is_default AND v.retired_at IS NULL`, userID).Scan(&consumption, &fuel, &wear)
		if errors.Is(err, pgx.ErrNoRows) {
			writeError(w, http.StatusConflict, "no_vehicle", "register a car first")
			return
		}
		if err != nil {
			writeError(w, http.StatusInternalServerError, "internal", "could not read your car")
			return
		}
		price, err := store.FuelPriceAt(r.Context(), d.Pool, origin.Lon, origin.Lat, vehicles.Fuel(fuel))
		if err != nil {
			writeError(w, http.StatusServiceUnavailable, "no_estimate",
				"no fuel price is on record, so there is nothing to estimate from")
			return
		}
		costPerKm = consumption / 100 * price.PriceEUR * wear
		dearest = 0
	}

	// The older of the two prices, because the figure is only as current as its
	// stalest input.
	asOf := petrol.UpdatedAt
	if diesel.UpdatedAt.Before(asOf) {
		asOf = diesel.UpdatedAt
	}

	estimate := domain.Estimate(domain.EstimateInputs{
		RouteKm:             route.DistanceMeters / 1000,
		RouteMin:            int(route.Duration.Minutes()) + 1,
		CostPerKmEUR:        costPerKm,
		CeilingCostPerKmEUR: dearest,
		// One passenger and the driver: the most a seat costs.
		Divisor:        2,
		TollShareCents: tollShareOf(route.Geometry, 2),
		TollCents:      tollShareOf(route.Geometry, 1),
		Version:        typical.Version,
		FuelPriceAsOf:  asOf.Format("2006-01-02"),
		RegionName:     region.Name,
	})

	// Nothing about this is worth keeping, and a cached estimate is a stale
	// price shown as a current one.
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, estimate)
}
