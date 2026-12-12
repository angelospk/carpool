package asks

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"carpool/internal/domain"
	"carpool/internal/geo"
	"carpool/internal/match"
	"carpool/internal/notices"
	"carpool/internal/outbox"
	"carpool/internal/store"
	"carpool/internal/tolls"
	"carpool/internal/vehicles"
)

// ErrNoCandidates means no driver is left to ask for this request.
var ErrNoCandidates = errors.New("asks: no remaining candidates for this request")

// AskNext finds the best driver who has not been asked yet and creates an ask.
//
// It is the single entry point for "approach the next driver", used when a
// request is first created, when an ask is declined, and when one expires. The
// asks(request_id, occurrence_id) unique index is what stops the same driver
// being asked twice after a re-rank or a restart.
func (s *Service) AskNext(ctx context.Context, requestID uuid.UUID) (uuid.UUID, error) {
	req, err := s.loadRequest(ctx, requestID)
	if err != nil {
		return uuid.Nil, err
	}
	if req.Status != "open" {
		// Already matched, cancelled, or an ask is live: nothing to do.
		return uuid.Nil, ErrNoCandidates
	}
	// Refused here as well as in the filter, because this is the cheaper of the
	// two places to find out and it saves an OSRM round trip per candidate.
	if req.PassengerStatus != "active" {
		return uuid.Nil, ErrNoCandidates
	}
	// A weekend request waits for a driver to offer: the driver says yes first
	// and only then is the passenger told (specs/WEEKEND.md).
	if req.Weekend {
		return uuid.Nil, ErrNoCandidates
	}

	candidates, err := match.Gross(ctx, s.pool, s.grossQuery(req))
	if err != nil {
		return uuid.Nil, err
	}

	scored := make([]match.Scored, 0, len(candidates))
	byID := make(map[string]match.Candidate, len(candidates))
	for _, c := range candidates {
		byID[c.OccurrenceID.String()] = c
		scored = append(scored, match.Scored{
			ID: c.OccurrenceID.String(),
			// The gross stage has no routed detour yet; ranking on the shared
			// distance is a cheap proxy that decides which candidates are worth
			// spending OSRM calls on.
			DetourMin: -c.SharedKm,
		})
	}
	if len(scored) == 0 {
		s.recordMiss(ctx, req.ID, s.notACandidate(ctx, req))
		return uuid.Nil, ErrNoCandidates
	}

	// The first car that passes but whose driver does not take the detour, so
	// the passenger can be told by how much it missed.
	var missedCar *match.Candidate
	for _, cand := range match.Rank(scored) {
		c := byID[cand.ID]

		insertion, price, basis, err := s.evaluate(ctx, c, req)
		if errors.Is(err, match.ErrNoViableInsertion) && missedCar == nil {
			missedCar = &c
		}
		if errors.Is(err, match.ErrPartyCapReached) || errors.Is(err, geo.ErrNoRoute) ||
			errors.Is(err, match.ErrNoViableInsertion) {
			// No room, no road, or no ordering inside what this driver agreed
			// to. All three mean the same thing here: try the next occurrence.
			continue
		}
		if err != nil {
			return uuid.Nil, err
		}

		askID, err := s.createAsk(ctx, req, c, insertion, price, basis, byMatcher)
		if errors.Is(err, errAskExists) || errors.Is(err, errNoRoomToAsk) {
			// Raced with another worker, or the seats were spoken for between
			// the filter and the lock. Either way, try the next occurrence.
			continue
		}
		if err != nil {
			return uuid.Nil, err
		}
		s.recordMiss(ctx, req.ID, nil)
		return askID, nil
	}

	var why *miss
	if missedCar != nil {
		m, err := s.missedBy(ctx, *missedCar, req)
		if err != nil {
			// The reason is a courtesy. Failing to find it is no reason to
			// fail the search.
			slog.Warn("measuring a missed detour", "request", req.ID, "error", err)
		} else {
			why = &m
		}
	}
	if why == nil {
		why = s.notACandidate(ctx, req)
	}
	s.recordMiss(ctx, req.ID, why)
	return uuid.Nil, ErrNoCandidates
}

// miss is why a car that passes was not asked: its driver takes no stops
// (no_stops), or the detour is longer than they take, in minutes of driving
// (detour_min) or kilometres (detour_km); need is what the pickup would take
// and limit what the driver agreed to. Or it was no candidate at all: see
// notACandidate.
type miss struct {
	reason      string
	need, limit float64
}

// missedBy measures the detour c's driver would need to take this request,
// with no limit, and says which of their limits it breaks.
func (s *Service) missedBy(ctx context.Context, c match.Candidate, req request) (miss, error) {
	if !c.Budget.AllowStops {
		return miss{reason: "no_stops"}, nil
	}
	itin, err := s.itinerary(ctx, c.OccurrenceID)
	if err != nil {
		return miss{}, err
	}
	ins, err := match.BestInsertion(ctx, s.router, itin, req.Origin, req.Destination)
	if err != nil {
		return miss{}, err
	}
	driving := ins.TotalDetourMin - float64(ins.NewStops)*match.StopDwell.Minutes()
	limitMin := float64(c.Budget.Min)
	if c.Budget.OffRoadMin != nil {
		limitMin = float64(*c.Budget.OffRoadMin)
	}
	if driving > limitMin {
		return miss{reason: "detour_min", need: driving, limit: limitMin}, nil
	}
	return miss{reason: "detour_km", need: ins.TotalDetourKm, limit: c.Budget.Km}, nil
}

// notACandidate is why a car that passes was not asked for a reason other
// than its detour: full, party_cap, luggage or off_corridor (QA 2026-10-17
// T F3, U F5). Nil when no car passes, and when finding out fails: the reason
// is a courtesy.
func (s *Service) notACandidate(ctx context.Context, req request) *miss {
	m, err := match.WhyMissed(ctx, s.pool, s.grossQuery(req))
	if err != nil {
		slog.Warn("finding why nobody was asked", "request", req.ID, "error", err)
		return nil
	}
	if m == nil {
		return nil
	}
	return &miss{reason: m.Reason, need: m.NeedKm, limit: m.LimitKm}
}

// recordMiss writes why the request's last search asked nobody, or clears it
// with a nil m. A failed write is logged, not returned: the search itself did
// not fail.
func (s *Service) recordMiss(ctx context.Context, requestID uuid.UUID, m *miss) {
	var reason *string
	var need, limit *float64
	if m != nil {
		reason, need, limit = &m.reason, &m.need, &m.limit
		if m.reason != "detour_min" && m.reason != "detour_km" && m.reason != "off_corridor" {
			need, limit = nil, nil
		}
	}
	if _, err := s.pool.Exec(ctx, `
		UPDATE ride_requests SET missed_reason = $2, missed_need = $3, missed_limit = $4
		 WHERE id = $1
		   AND (missed_reason, missed_need, missed_limit) IS DISTINCT FROM ($2::text, $3::real, $4::real)`,
		requestID, reason, need, limit); err != nil {
		slog.Warn("recording why nobody was asked", "request", requestID, "error", err)
	}
}

// request is the subset of a ride request the ask flow needs.
type request struct {
	ID          uuid.UUID
	PassengerID uuid.UUID
	Origin      geo.Point
	Destination geo.Point
	WindowStart time.Time
	WindowEnd   time.Time
	Seats       int
	Status      string
	// PassengerStatus is the account's, not the request's. Somebody suspended
	// between asking and being answered must not have drivers approached on
	// their behalf.
	PassengerStatus string
	// Luggage is what this passenger is bringing, which decides which drivers
	// are worth asking at all.
	Luggage domain.Luggage
	// LuggageCount is how many of them. A driver who takes suitcases and has one
	// place left is not worth asking about three.
	LuggageCount int
	RequestKm    float64
	// Target names the one occurrence a repeat is aimed at. Nil for an ordinary
	// request, which is free to go to whichever driver ranks best.
	Target *uuid.UUID
	// Weekend marks a request made from a weekend plan, which the matcher
	// never asks anybody about.
	Weekend bool
}

func (s *Service) loadRequest(ctx context.Context, id uuid.UUID) (request, error) {
	var r request
	err := s.pool.QueryRow(ctx, `
		SELECT rr.id, rr.passenger_id,
		       ST_X(rr.origin), ST_Y(rr.origin), ST_X(rr.destination), ST_Y(rr.destination),
		       rr.window_start, rr.window_end, rr.seats, rr.status, rr.target_occurrence_id,
		       ST_Distance(rr.origin::geography, rr.destination::geography) / 1000,
		       rr.luggage, rr.luggage_count, u.status, rr.weekend_plan_id IS NOT NULL
		FROM ride_requests rr
		JOIN users u ON u.id = rr.passenger_id
		WHERE rr.id = $1`, id).Scan(
		&r.ID, &r.PassengerID,
		&r.Origin.Lon, &r.Origin.Lat, &r.Destination.Lon, &r.Destination.Lat,
		&r.WindowStart, &r.WindowEnd, &r.Seats, &r.Status, &r.Target, &r.RequestKm,
		&r.Luggage, &r.LuggageCount, &r.PassengerStatus, &r.Weekend)
	if errors.Is(err, pgx.ErrNoRows) {
		return request{}, ErrNoCandidates
	}
	if err != nil {
		return request{}, fmt.Errorf("asks: loading request: %w", err)
	}
	return r, nil
}

// The rule this used to implement — a declined driver is never re-asked about
// the same request — now lives in the gross filter's SQL, because it has to be
// applied before the candidate limit rather than to what survives it.

// evaluate runs the fine stage for one candidate: snap the stops, find the best
// insertion, and price it.
func (s *Service) evaluate(ctx context.Context, c match.Candidate, req request) (match.Insertion, int, domain.Basis, error) {
	itin, err := s.itinerary(ctx, c.OccurrenceID)
	if err != nil {
		return match.Insertion{}, 0, domain.Basis{}, err
	}

	// Within what this trip's driver agreed to, rather than the cheapest of all
	// orderings tested against it afterwards: an ordering that fits is worth
	// more to both of them than the one that costs the driver least.
	insertion, err := match.BestInsertionWithin(ctx, s.router, itin, req.Origin, req.Destination, c.Budget)
	if err != nil {
		return match.Insertion{}, 0, domain.Basis{}, err
	}

	// What this passenger is carried, along this driver's road: the arc of the
	// route between the points their two stops sit on. Not the line between
	// their own stops, which is what this used to be and which is never a
	// distance anybody drives — on a river with one bridge it is not close to
	// one either, and every such ride fell under the driver's free-below
	// threshold and was given away.
	//
	// The figure is already here. The gross filter measures this same arc in
	// PostGIS to decide whether an overlap is worth an offer at all, so every
	// candidate arrives carrying it, and the filter that admitted this one has
	// already established that it is positive and that the stops are in order.
	// Measuring it again in Go would be a second answer to a settled question.
	pricing, err := s.pricingInputs(ctx, c.OccurrenceID, c.SharedKm)
	if err != nil {
		return match.Insertion{}, 0, domain.Basis{}, err
	}

	// What this passenger owes for barriers is not proportional to anything —
	// it depends on which ones they are actually in the car for. A rider joining
	// after the last toll plaza owes nothing towards it.
	share, err := s.tollShare(ctx, c.OccurrenceID, req)
	if err != nil {
		return match.Insertion{}, 0, domain.Basis{}, err
	}
	pricing.TollShareCents = share

	cents, basis := domain.SuggestedPrice(pricing)
	return insertion, cents, basis, nil
}

// itinerary builds the driver's current plan: their endpoints plus the stops of
// everyone already booked.
func (s *Service) itinerary(ctx context.Context, occurrenceID uuid.UUID) (match.Itinerary, error) {
	var it match.Itinerary
	var viaLon, viaLat, viaAt *float64
	err := s.pool.QueryRow(ctx, `
		SELECT ST_X(t.origin), ST_Y(t.origin), ST_X(t.destination), ST_Y(t.destination),
		       ST_X(t.via), ST_Y(t.via), ST_LineLocatePoint(t.route_geom, t.via)
		FROM trip_occurrences o JOIN route_templates t ON t.id = o.template_id
		WHERE o.id = $1`, occurrenceID).Scan(
		&it.Origin.Lon, &it.Origin.Lat, &it.Destination.Lon, &it.Destination.Lat,
		&viaLon, &viaLat, &viaAt)
	if err != nil {
		return match.Itinerary{}, fmt.Errorf("asks: loading itinerary endpoints: %w", err)
	}

	// Each stop with how far along the stored road it lies, so the via can go
	// in its place among them.
	rows, err := s.pool.Query(ctx, `
		SELECT b.id, ST_X(b.pickup_point), ST_Y(b.pickup_point),
		           ST_X(b.dropoff_point), ST_Y(b.dropoff_point),
		       ST_LineLocatePoint(t.route_geom, b.pickup_point),
		       ST_LineLocatePoint(t.route_geom, b.dropoff_point)
		FROM bookings b
		JOIN trip_occurrences o ON o.id = b.occurrence_id
		JOIN route_templates t ON t.id = o.template_id
		WHERE b.occurrence_id = $1 AND b.status IN ('confirmed','completed')
		ORDER BY b.created_at, b.id`, occurrenceID)
	if err != nil {
		return match.Itinerary{}, fmt.Errorf("asks: loading existing stops: %w", err)
	}
	defer rows.Close()

	var along []float64
	for rows.Next() {
		var id uuid.UUID
		var pickup, dropoff geo.Point
		var pickupAt, dropoffAt float64
		if err := rows.Scan(&id, &pickup.Lon, &pickup.Lat, &dropoff.Lon, &dropoff.Lat,
			&pickupAt, &dropoffAt); err != nil {
			return match.Itinerary{}, fmt.Errorf("asks: scanning stop: %w", err)
		}
		it.Stops = append(it.Stops,
			match.Stop{Point: pickup, Kind: match.StopPickup, PartyID: id.String()},
			match.Stop{Point: dropoff, Kind: match.StopDropoff, PartyID: id.String()},
		)
		along = append(along, pickupAt, dropoffAt)
	}
	if err := rows.Err(); err != nil {
		return match.Itinerary{}, err
	}

	// The road the driver picked, when it was not the fastest: the via goes
	// before the first stop that lies beyond it, so every route the matcher
	// tries stays on that road.
	if viaLon != nil && viaLat != nil && viaAt != nil {
		at := len(it.Stops)
		for i, f := range along {
			if f > *viaAt {
				at = i
				break
			}
		}
		via := match.Stop{Point: geo.Point{Lon: *viaLon, Lat: *viaLat}, Kind: match.StopVia}
		it.Stops = append(it.Stops[:at], append([]match.Stop{via}, it.Stops[at:]...)...)
	}
	return it, nil
}

// pricingInputs gathers the driver, car and fuel figures the formula needs.
//
// The fuel price comes from where the trip starts and from what the car burns.
// It used to come from the driver's home region, and from a single number that
// covered petrol and diesel alike. Both were fine while the app ran in one
// prefecture with one figure; nationally the first prices an Αθήνα → Πάτρα run
// off an address in Έβρος, and the second quotes a diesel as though it drank
// petrol on top of a consumption figure that is already fuel-specific.
func (s *Service) pricingInputs(ctx context.Context, occurrenceID uuid.UUID, tripKm float64) (domain.PricingInputs, error) {
	var in domain.PricingInputs
	in.TripKm = tripKm
	in.TripKmSource = domain.TripKmDriverRoute

	var mode string
	var lon, lat float64
	var fuel string
	err := s.pool.QueryRow(ctx, `
		SELECT v.consumption_l_100km, v.consumption_source, d.wear_factor, d.free_below_km,
		       o.pricing_mode, o.seats_total, o.contribution_share,
		       ST_X(t.origin), ST_Y(t.origin), v.fuel
		FROM trip_occurrences o
		JOIN route_templates t ON t.id = o.template_id
		JOIN driver_profiles d ON d.user_id = t.driver_id
		-- The occurrence's car, not the template's and not the driver's current
		-- default. A driver who swaps cars in March must not reprice a trip
		-- somebody booked in February, and a passenger is looking for the car
		-- they were told about.
		JOIN vehicles v ON v.id = o.vehicle_id
		WHERE o.id = $1`, occurrenceID).Scan(
		&in.FuelConsumptionLPer100Km, &in.ConsumptionSource, &in.WearFactor, &in.FreeBelowKm,
		&mode, &in.OfferedSeats, &in.ContributionShare, &lon, &lat, &fuel)
	if err != nil {
		return domain.PricingInputs{}, fmt.Errorf("asks: loading pricing inputs: %w", err)
	}
	in.Mode = domain.PricingMode(mode)

	price, err := store.FuelPriceAt(ctx, s.pool, lon, lat, vehicles.Fuel(fuel))
	if err != nil {
		return domain.PricingInputs{}, fmt.Errorf("asks: pricing fuel at the origin: %w", err)
	}
	in.FuelPriceEUR = price.PriceEUR
	in.Fuel = fuel
	in.RegionName = price.RegionName
	in.PriceIsRegional = price.Regional
	in.PriceSource = price.Source

	return in, nil
}

// tollShare works out this passenger's part of the motorway tolls on the
// driver's route: the barriers between where they get in and where they get
// out, each divided among the people aboard when it is paid.
//
// A route with no tolls, geometry we cannot read, or a station whose price the
// dataset does not know all come back as zero rather than as an error: a
// suggested contribution that is missing its toll component is worth far more
// to a pilot than an ask that never reaches a driver.
//
// also are passengers not booked yet who will be aboard: the one an accept is
// about to let on, when the other offers are re-quoted against it.
func (s *Service) tollShare(ctx context.Context, occurrenceID uuid.UUID, req request, also ...rider) (int, error) {
	if s.tolls == nil {
		return 0, nil
	}

	var encoded string
	err := s.pool.QueryRow(ctx,
		`SELECT ST_AsEncodedPolyline(route_geom, 6) FROM trip_occurrences WHERE id = $1`,
		occurrenceID).Scan(&encoded)
	if err != nil {
		return 0, fmt.Errorf("asks: loading route geometry: %w", err)
	}

	route, err := geo.DecodePolylinePrecision(encoded, 6)
	if err != nil || len(route) < 2 {
		return 0, nil
	}

	gates, priced := s.tolls.Match(route).Gates(tolls.Car)
	if !priced || len(gates) == 0 {
		return 0, nil
	}

	from, to, err := tolls.Segment(route, req.Origin, req.Destination)
	if err != nil {
		// This passenger's own stops do not lie along the route in order. The
		// gross match already refuses such candidates (RISKS 8), and if one ever
		// arrives here the ask is worth more than its toll component.
		return 0, nil
	}

	riders, err := s.ridersAboard(ctx, occurrenceID, route)
	if err != nil {
		return 0, err
	}
	for _, a := range also {
		if f, t, err := tolls.Segment(route, a.pickup, a.dropoff); err == nil {
			riders = append(riders, tolls.Rider{ID: a.id, FromMetres: f, ToMetres: t})
		}
	}
	riders = append(riders, tolls.Rider{ID: req.ID.String(), FromMetres: from, ToMetres: to})

	shares, err := tolls.Split(gates, riders)
	if err != nil {
		return 0, nil // a backwards segment is the matcher's problem, not the price's
	}
	return shares.Riders[req.ID.String()], nil
}

// rider is a passenger placed by their two stops.
type rider struct {
	id              string
	pickup, dropoff geo.Point
}

// ridersAboard is everyone already booked onto this occurrence, placed along
// the route. The passenger being priced is added by the caller.
func (s *Service) ridersAboard(
	ctx context.Context, occurrenceID uuid.UUID, route []geo.Point,
) ([]tolls.Rider, error) {
	rows, err := s.pool.Query(ctx, `
		SELECT id, ST_X(pickup_point), ST_Y(pickup_point),
		           ST_X(dropoff_point), ST_Y(dropoff_point)
		FROM bookings
		WHERE occurrence_id = $1 AND status IN ('confirmed','completed')`, occurrenceID)
	if err != nil {
		return nil, fmt.Errorf("asks: loading riders: %w", err)
	}
	defer rows.Close()

	var riders []tolls.Rider
	for rows.Next() {
		var id uuid.UUID
		var pickup, dropoff geo.Point
		if err := rows.Scan(&id, &pickup.Lon, &pickup.Lat, &dropoff.Lon, &dropoff.Lat); err != nil {
			return nil, fmt.Errorf("asks: scanning rider: %w", err)
		}
		from, to, err := tolls.Segment(route, pickup, dropoff)
		if err != nil {
			continue // a booking the geometry no longer supports; not this price's problem
		}
		riders = append(riders, tolls.Rider{ID: id.String(), FromMetres: from, ToMetres: to})
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("asks: reading riders: %w", err)
	}
	return riders, nil
}

// errAskExists signals that a pending ask already existed for this request.
var errAskExists = errors.New("asks: an ask already exists")

// minDriveAnswer is the least time a driver on a drive is given to answer: an
// offer whose deadline is nearer than this is not created.
const minDriveAnswer = 2 * time.Minute

// errNoRoomToAsk signals that every remaining seat on this occurrence is
// already promised to somebody, so the next candidate should be tried instead.
var errNoRoomToAsk = errors.New("asks: no unspoken-for seat on this occurrence")

// createAsk writes the ask and queues the push, in one transaction: to the
// driver when the matcher is asking them, to the passenger when a driver is
// offering a seat.
func (s *Service) createAsk(
	ctx context.Context, req request, c match.Candidate,
	insertion match.Insertion, priceCents int, basis domain.Basis, by askedBy,
) (uuid.UUID, error) {
	// Marshalled here rather than in the SQL so that a basis that cannot be
	// encoded fails loudly instead of storing a null next to a real price.
	encoded, err := json.Marshal(basis)
	if err != nil {
		return uuid.Nil, fmt.Errorf("asks: encoding the pricing basis: %w", err)
	}

	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return uuid.Nil, fmt.Errorf("asks: begin: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// Both people, before anything else they own. A status read on its own is a
	// filter and not a gate: suspension can commit between the read and this
	// insert, and the cascade that withdraws somebody's live work has already
	// been past by then, so the ask it did not see survives it. Suspension takes
	// the user row FOR UPDATE first, so sharing it here is what makes the two
	// orders agree and the outcome decided rather than raced.
	//
	// Offers to one passenger are also made one at a time: lockParticipants
	// shares the row, so two of their requests matched at once would both pass
	// the overlap check below. Accept and standing.Approve take the same lock,
	// each before any row lock, so it cannot deadlock against them.
	if _, err := tx.Exec(ctx, match.PassengerLockSQL, req.PassengerID); err != nil {
		return uuid.Nil, fmt.Errorf("asks: locking the passenger's offers: %w", err)
	}
	if err := lockParticipants(ctx, tx, c.DriverID, req.PassengerID); err != nil {
		if errors.Is(err, errNotActive) || errors.Is(err, errBlocked) {
			// Both mean the same thing to a search: not this driver, try the
			// next one.
			return uuid.Nil, errNoRoomToAsk
		}
		return uuid.Nil, err
	}

	// Lock the occurrence before the request. Accepting an ask takes the
	// occurrence first and touches the request after it, so this is the order
	// that already exists; taking the two the other way round here would let an
	// accept and an ask deadlock against each other.
	//
	// The filter that produced this candidate made the same seat check, but it
	// made it without a lock and possibly seconds ago. Two workers waking two
	// requests for the same newly published trip both pass it and only this
	// recount, under the lock, stops them both writing an offer.
	var seatsFree int
	var departs time.Time
	if err := tx.QueryRow(ctx, `
		SELECT seats_free, depart_earliest FROM trip_occurrences
		WHERE id = $1 AND status = 'scheduled'
		FOR UPDATE`, c.OccurrenceID).Scan(&seatsFree, &departs); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			// Cancelled or gone between the filter and here. Not this request's
			// problem, and not something retrying fixes.
			return uuid.Nil, errNoRoomToAsk
		}
		return uuid.Nil, fmt.Errorf("asks: locking occurrence: %w", err)
	}

	// What the passenger is told the day is, whatever a drive does to departs.
	scheduled := departs

	// The clock is read here, after the row is held, and everything below uses
	// this one instant. The filter that chose this candidate checked that the
	// departure had not gone, but it checked seconds ago and without the lock,
	// and a departure crossing in between would otherwise produce an offer whose
	// deadline is already in the past: a push for a car that has left, a request
	// moved to 'asking' with nothing live behind it, and a wait for the sweeper
	// to undo it. Refused instead, so the next candidate is tried at once.
	now := s.clock.Now()

	// A drive is open past its minute, and an offer on one ends at the last
	// moment this passenger can still be told and be at the road before the
	// car. Read in its own statement after the lock, for the reason given
	// below the next one.
	//
	// The whole readiness rule is asked again, not only the deadline: the
	// driver may have changed the minute while this candidate was being
	// routed, and an offer the passenger cannot make would hold a seat.
	var pinned, open, ready bool
	var deadline *time.Time
	fromAt, fromF := match.DriveFrom("o", "$3::timestamptz")
	fraction := "(ST_LineLocatePoint(o.route_geom, ST_ClosestPoint(o.route_geom, rr.origin)) - " + fromF + ")"
	const walk = "ST_Distance(o.route_geom::geography, rr.origin::geography)"
	if err := tx.QueryRow(ctx, `
		SELECT o.drive_set_at IS NOT NULL, `+match.DriveOpen("o", "$3")+`,
		       o.drive_set_at IS NULL OR COALESCE(`+match.DriveReady(fromAt, "o.route_min", fraction, walk,
		"GREATEST(rr.window_start, $3::timestamptz)", "rr.window_end", match.DriveLateBy("o."))+`, false),
		       CASE WHEN o.drive_set_at IS NOT NULL
		            THEN `+match.DriveDeadline(fromAt, "o.route_min", fraction, walk)+` END
		  FROM trip_occurrences o `+match.DriveCar("o", "$3")+`, ride_requests rr
		 WHERE o.id = $1 AND rr.id = $2`, c.OccurrenceID, req.ID, now).Scan(&pinned, &open, &ready, &deadline); err != nil {
		return uuid.Nil, fmt.Errorf("asks: reading the drive: %w", err)
	}
	// An offer cannot outlive the car it is for. The half hour is how long a
	// driver is given to answer, not a promise that the answer still means
	// something: a trip leaving in ten minutes would otherwise sit on their
	// phone as a live offer for twenty minutes after it left, and hold the
	// passenger's request against a candidate that could only ever have said no.
	// Ending it at the departure hands them back to the sweeper, which reopens
	// the request and looks for somebody who has not gone yet.
	expiresAt := now.Add(DefaultTTL)
	if pinned && deadline != nil {
		moving := !now.Before(departs)
		departs = *deadline
		// A driver on the road answers with one tap or not at all, and the
		// pickup gets nearer every minute: a short answer window frees the
		// passenger for somebody else quickly.
		if moving && now.Add(MovingTTL).Before(expiresAt) {
			expiresAt = now.Add(MovingTTL)
		}
	}
	if departs.Before(expiresAt) {
		expiresAt = departs
	}
	// A driver's offer is read by a passenger who is not looking at the phone:
	// it lives a day, or until two hours before the car leaves.
	//
	// The lead time counts back from the departure itself, not from the pickup
	// deadline a drive has put in departs; and the offer still ends no later
	// than that deadline, so it cannot outlive the moment the passenger can no
	// longer be at the road.
	if by == byDriver {
		cutoff := departs
		expiresAt = scheduled.Add(-OfferLeadTime)
		if latest := now.Add(OfferTTL); latest.Before(expiresAt) {
			expiresAt = latest
		}
		if cutoff.Before(expiresAt) {
			expiresAt = cutoff
		}
	}

	if !open || !ready || (pinned && deadline == nil) {
		return uuid.Nil, errNoRoomToAsk
	}
	if by == byDriver && expiresAt.Before(now.Add(MinOfferLife)) {
		return uuid.Nil, ErrTooLate
	}
	// An offer that would lapse before the driver can unlock the phone and
	// answer it is not sent: it would only take the passenger's request out of
	// play for a question nobody could answer. Judged on the expiry exactly as
	// it will be written, so a one-off leaving in a minute is refused too, not
	// only a pinned drive.
	if expiresAt.Before(now.Add(minDriveAnswer)) {
		return uuid.Nil, errNoRoomToAsk
	}

	// The filter skipped trips overlapping one this passenger holds, but two
	// of their requests matched at once both read before either wrote. The
	// advisory lock above serialises them, so this read is final.
	//
	// And retired while this candidate was being routed: the departure keeps
	// the seats it has and takes nobody new. Read in this statement, after the
	// lock, so a retirement that committed while the lock was awaited is seen.
	var holds, active bool
	if err := tx.QueryRow(ctx, `SELECT `+match.PassengerHolds("o", "$2::uuid", "$3", "NULL")+`, t.active
		  FROM trip_occurrences o JOIN route_templates t ON t.id = o.template_id
		 WHERE o.id = $1`, c.OccurrenceID, req.PassengerID, now).Scan(&holds, &active); err != nil {
		return uuid.Nil, fmt.Errorf("asks: reading the passenger's other trips: %w", err)
	}
	if holds || !active {
		return uuid.Nil, errNoRoomToAsk
	}

	// The budget the insertion was routed under was read before the lock. A
	// driver who lowered it since — "0′" mid-drive — must not get an offer
	// that only fits the old one.
	var budget match.Budget
	if err := tx.QueryRow(ctx, `
		SELECT allow_stops, detour_km, detour_min, drive_detour_min
		  FROM trip_occurrences WHERE id = $1`, c.OccurrenceID).
		Scan(&budget.AllowStops, &budget.Km, &budget.Min, &budget.OffRoadMin); err != nil {
		return uuid.Nil, fmt.Errorf("asks: reading the budget: %w", err)
	}
	if !insertion.WithinBudget(budget) {
		return uuid.Nil, errNoRoomToAsk
	}

	// Counted in its own statement, after the lock is held, and this separation
	// is load-bearing rather than tidiness. Under READ COMMITTED a SELECT ...
	// FOR UPDATE that waits for another transaction rechecks only the locked
	// row's own conditions when it wakes; a subquery in the same statement keeps
	// the snapshot it started with. Folding the count into the locking query
	// therefore counts the asks as they were before the wait, and two workers
	// racing for the last seat both find it free. Measured, not reasoned about:
	// the concurrency test fails exactly that way when the two are one query.
	var spokenFor int
	if err := tx.QueryRow(ctx,
		`SELECT `+match.SeatsSpokenFor("$1", "$2"), c.OccurrenceID, now).
		Scan(&spokenFor); err != nil {
		return uuid.Nil, fmt.Errorf("asks: counting offers on the occurrence: %w", err)
	}
	if seatsFree-spokenFor < req.Seats {
		return uuid.Nil, errNoRoomToAsk
	}

	// Lock the request so two workers cannot both create the "next" ask.
	var status string
	if err := tx.QueryRow(ctx,
		`SELECT status FROM ride_requests WHERE id = $1 FOR UPDATE`, req.ID).Scan(&status); err != nil {
		return uuid.Nil, fmt.Errorf("asks: locking request: %w", err)
	}
	if status != "open" {
		return uuid.Nil, errAskExists
	}

	// The ask shows the passenger their own origin and destination. The snapped
	// stops on the driver's road network are recomputed at accept time, against
	// the itinerary as it stands then.
	pickup, dropoff := req.Origin, req.Destination

	// The start of a booking's trace: this request met this departure. Ids only,
	// and logged under the request lock, so a race lost above says nothing.
	slog.Info("match.selected", "request_id", req.ID, "occurrence_id", c.OccurrenceID,
		"trace_id", req.ID, "offered_by", string(by))

	var askID uuid.UUID
	err = tx.QueryRow(ctx, `
		INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km,
		                  pickup_point, dropoff_point, suggested_price_eur, pricing_basis,
		                  itinerary_version, expires_at, offered_by)
		VALUES ($1, $2, $3, $4,
		        ST_SetSRID(ST_MakePoint($5, $6), 4326),
		        ST_SetSRID(ST_MakePoint($7, $8), 4326),
		        $9, $10, $11, $12, $13)
		RETURNING id`,
		req.ID, c.OccurrenceID, insertion.DetourMin, insertion.DetourKm,
		pickup.Lon, pickup.Lat, dropoff.Lon, dropoff.Lat,
		float64(priceCents)/100, encoded, c.ItineraryVersion, expiresAt, string(by)).Scan(&askID)
	if err != nil {
		if isUniqueViolation(err) {
			return uuid.Nil, errAskExists
		}
		return uuid.Nil, fmt.Errorf("asks: creating ask: %w", err)
	}

	if _, err := tx.Exec(ctx,
		`UPDATE ride_requests SET status = 'asking', updated_at = now() WHERE id = $1`, req.ID); err != nil {
		return uuid.Nil, fmt.Errorf("asks: marking request asking: %w", err)
	}

	if by == byDriver {
		var driver string
		if err := tx.QueryRow(ctx, `SELECT name FROM users WHERE id = $1`, c.DriverID).Scan(&driver); err != nil {
			return uuid.Nil, fmt.Errorf("asks: reading the driver's name: %w", err)
		}
		msg, err := notices.Offer(req.PassengerID, askID, driver, dayPhrase(scheduled))
		if err != nil {
			return uuid.Nil, err
		}
		if err := outbox.Enqueue(ctx, tx, msg, s.clock.Now()); err != nil {
			return uuid.Nil, err
		}
	} else {
		// A drive's offer is answered with one tap on the notification.
		msg, err := notices.Ask(c.DriverID, askID, c.OccurrenceID, req.ID, insertion.DetourMin, pinned)
		if err != nil {
			return uuid.Nil, err
		}
		if err := outbox.Enqueue(ctx, tx, msg, s.clock.Now()); err != nil {
			return uuid.Nil, err
		}
	}

	if err := tx.Commit(ctx); err != nil {
		return uuid.Nil, fmt.Errorf("asks: commit: %w", err)
	}
	// After the commit, so the log never describes a rolled-back ask. Ids only.
	trace := []any{
		"request_id", req.ID, "ask_id", askID, "occurrence_id", c.OccurrenceID, "trace_id", req.ID,
	}
	slog.Info("ask.created", append(trace, "offered_by", string(by))...)
	event := notices.AskCreated
	if by == byDriver {
		event = notices.DriverOffer
	}
	slog.Info("push.enqueued", append(trace, "event", string(event))...)
	return askID, nil
}

// isUniqueViolation reports whether err is a Postgres unique-constraint error.
func isUniqueViolation(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == "23505"
}
