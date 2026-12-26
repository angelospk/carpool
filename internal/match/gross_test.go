package match_test

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/domain"
	"carpool/internal/match"
	"carpool/internal/store"
	"carpool/internal/store/testdb"
)

// The fixtures below are laid out around Alexandroupoli, in the Evros region.
// A degree of longitude at 41°N is about 84 km and a degree of latitude about
// 111 km, so the coordinates are chosen to make the distances obvious:
//
//	corridor  — a straight west→east line along latitude 40.85 from lon 25.80
//	            to 26.00, roughly 17 km long.
//	The passenger's origin and destination sit just off that line unless a test
//	says otherwise.
const (
	corridorWKT = "LINESTRING(25.80 40.85, 26.00 40.85)"
	// The reverse corridor traverses exactly the same ground east→west.
	reverseCorridorWKT = "LINESTRING(26.00 40.85, 25.80 40.85)"
	// A crossing route runs south→north through the middle of the corridor,
	// sharing only the crossing point.
	crossingWKT = "LINESTRING(25.90 40.75, 25.90 40.95)"
	// The same corridor, but with a loop in the middle that brings the road
	// back over the line it came in on: west along 40.85, north, west again,
	// then south across its own path at (25.86, 40.85) before rejoining. Real
	// OSRM output does this at every grade-separated junction, so a matcher
	// that only ever sees lines with no crossings has not been tested against
	// the roads it runs on.
	selfCrossingCorridorWKT = "LINESTRING(25.80 40.85, 25.88 40.85, 25.88 40.87, " +
		"25.86 40.87, 25.86 40.84, 25.90 40.84, 25.90 40.85, 26.00 40.85)"
)

type fixture struct {
	pool     *pgxpool.Pool
	regionID uuid.UUID
	driverID uuid.UUID
}

func setup(t *testing.T) *fixture {
	t.Helper()
	ctx := context.Background()
	pool := testdb.Fresh(t)
	if err := store.Migrate(ctx, pool); err != nil {
		t.Fatalf("Migrate: %v", err)
	}

	f := &fixture{pool: pool}

	// A crude region box around Evros is enough; admissibility is enforced at
	// creation time, not during matching.
	err := pool.QueryRow(ctx, `
		INSERT INTO regions (name, boundary)
		VALUES ('Έβρος', ST_Multi(ST_GeomFromText('POLYGON((25.3 40.3, 26.7 40.3, 26.7 41.8, 25.3 41.8, 25.3 40.3))', 4326)))
		RETURNING id`).Scan(&f.regionID)
	if err != nil {
		t.Fatalf("seeding region: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO fuel_prices (region_id, fuel, price_eur, source)
		VALUES (NULL, 'petrol', 1.859, 'test'), (NULL, 'diesel', 1.729, 'test')`); err != nil {
		t.Fatalf("seeding fuel prices: %v", err)
	}

	err = pool.QueryRow(ctx, `
		INSERT INTO users (date_of_birth, phone, name, home_region_id)
		VALUES (DATE '1990-01-01', '+306900000001', 'Driver', $1) RETURNING id`, f.regionID).Scan(&f.driverID)
	if err != nil {
		t.Fatalf("seeding driver user: %v", err)
	}

	_, err = pool.Exec(ctx, `
		INSERT INTO driver_profiles (user_id, car_model, car_plate, notify_radius_km, detour_budget_min)
		VALUES ($1, 'Yaris', 'ABC-1234', 2.0, 10)`, f.driverID)
	if err != nil {
		t.Fatalf("seeding driver profile: %v", err)
	}
	testdb.GiveEveryDriverACar(t, pool)

	return f
}

// addOccurrence inserts a template plus one scheduled occurrence on the given
// route line, and returns the occurrence id.
func (f *fixture) addOccurrence(t *testing.T, routeWKT string, opts ...func(*occurrenceOpts)) uuid.UUID {
	t.Helper()
	ctx := context.Background()

	o := occurrenceOpts{
		departEarliest: time.Date(2026, time.July, 30, 7, 0, 0, 0, time.UTC),
		departLatest:   time.Date(2026, time.July, 30, 8, 0, 0, 0, time.UTC),
		seatsFree:      3,
		status:         "scheduled",
		routeKm:        17.0,
	}
	for _, opt := range opts {
		opt(&o)
	}

	var templateID uuid.UUID
	err := f.pool.QueryRow(ctx, `
		INSERT INTO route_templates (
			driver_id, vehicle_id, origin, destination, origin_label, destination_label,
			route_geom, route_km, route_min, osrm_data_version)
		VALUES ($1, (SELECT id FROM vehicles WHERE owner_id = $1 AND is_default),
			ST_StartPoint(ST_GeomFromText($2, 4326)),
			ST_EndPoint(ST_GeomFromText($2, 4326)),
			'A', 'B',
			ST_GeomFromText($2, 4326), $3, 20, 'test')
		RETURNING id`, f.driverID, routeWKT, o.routeKm).Scan(&templateID)
	if err != nil {
		t.Fatalf("inserting route template: %v", err)
	}

	var occurrenceID uuid.UUID
	err = f.pool.QueryRow(ctx, `
		INSERT INTO trip_occurrences (
			template_id, vehicle_id, service_date, depart_earliest, depart_latest,
			seats_total, seats_free, status, template_revision,
			route_geom, route_km, route_min, pricing_mode)
		VALUES ($1, (SELECT vehicle_id FROM route_templates WHERE id = $1), $2::date, $3, $4, 3, $5, $6, 1,
			ST_GeomFromText($7, 4326), $8, 20, 'formula')
		RETURNING id`,
		templateID, o.departEarliest.Format("2006-01-02"), o.departEarliest, o.departLatest,
		o.seatsFree, o.status, routeWKT, o.routeKm).Scan(&occurrenceID)
	if err != nil {
		t.Fatalf("inserting occurrence: %v", err)
	}
	return occurrenceID
}

type occurrenceOpts struct {
	departEarliest time.Time
	departLatest   time.Time
	seatsFree      int
	status         string
	routeKm        float64
}

func withSeatsFree(n int) func(*occurrenceOpts) {
	return func(o *occurrenceOpts) { o.seatsFree = n }
}
func withStatus(s string) func(*occurrenceOpts) {
	return func(o *occurrenceOpts) { o.status = s }
}
func withWindow(start, end time.Time) func(*occurrenceOpts) {
	return func(o *occurrenceOpts) { o.departEarliest, o.departLatest = start, end }
}

// query is a request travelling west→east along the corridor: pickup near the
// western end, dropoff near the eastern end.
func query() match.GrossQuery {
	return match.GrossQuery{
		Origin:      match.Point{Lon: 25.82, Lat: 40.851},
		Destination: match.Point{Lon: 25.98, Lat: 40.851},
		WindowStart: time.Date(2026, time.July, 30, 6, 30, 0, 0, time.UTC),
		WindowEnd:   time.Date(2026, time.July, 30, 9, 0, 0, 0, time.UTC),
		Seats:       1,
		RequestKm:   13.5,
	}
}

func TestGrossMatchAcceptsASameDirectionRoute(t *testing.T) {
	f := setup(t)
	want := f.addOccurrence(t, corridorWKT)

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	if len(got) != 1 {
		t.Fatalf("got %d candidates, want 1: %+v", len(got), got)
	}
	if got[0].OccurrenceID != want {
		t.Errorf("candidate = %v, want %v", got[0].OccurrenceID, want)
	}
	if !(got[0].FractionOrigin < got[0].FractionDest) {
		t.Errorf("pickup fraction %v should precede dropoff fraction %v",
			got[0].FractionOrigin, got[0].FractionDest)
	}
}

func TestGrossMatchRejectsAReverseDirectionRoute(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, reverseCorridorWKT)

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	// The buffer overlap is total — only the along-line ordering check can
	// reject this, which is exactly why it exists.
	if len(got) != 0 {
		t.Fatalf("a route driven in the opposite direction must be rejected, got %+v", got)
	}
}

func TestGrossMatchRejectsAPerpendicularCrossingRoute(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, crossingWKT)

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	if len(got) != 0 {
		t.Fatalf("a route merely crossing the corridor must be rejected, got %+v", got)
	}
}

func TestGrossMatchRejectsAnOverlapBelowTheSharedFractionFloor(t *testing.T) {
	f := setup(t)
	// The driver's route covers only the first ~1.7 km of the corridor, so the
	// shared distance falls far below max(1 km, 20% of the 13.5 km request).
	f.addOccurrence(t, "LINESTRING(25.80 40.85, 25.82 40.85)", func(o *occurrenceOpts) { o.routeKm = 1.7 })

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	if len(got) != 0 {
		t.Fatalf("an overlap below the shared-distance floor must be rejected, got %+v", got)
	}
}

func TestGrossMatchRejectsAPickupBeyondTheDriverNotifyRadius(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, corridorWKT)

	q := query()
	// 0.05° of latitude is about 5.5 km north of the corridor, well beyond the
	// driver's 2 km notify radius.
	q.Origin = match.Point{Lon: 25.82, Lat: 40.90}

	got, err := match.Gross(context.Background(), f.pool, q)
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	if len(got) != 0 {
		t.Fatalf("a pickup outside the notify radius must be rejected, got %+v", got)
	}
}

func TestGrossMatchRejectsOccurrencesWithoutEnoughFreeSeats(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, corridorWKT, withSeatsFree(0))

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	if len(got) != 0 {
		t.Fatalf("a full occurrence must be rejected, got %+v", got)
	}
}

func TestGrossMatchRejectsOccurrencesThatAreNotScheduled(t *testing.T) {
	for _, status := range []string{"started", "completed", "cancelled"} {
		t.Run(status, func(t *testing.T) {
			f := setup(t)
			f.addOccurrence(t, corridorWKT, withStatus(status))

			got, err := match.Gross(context.Background(), f.pool, query())
			if err != nil {
				t.Fatalf("Gross: %v", err)
			}

			if len(got) != 0 {
				t.Fatalf("a %s occurrence must be rejected, got %+v", status, got)
			}
		})
	}
}

func TestGrossMatchRejectsANonOverlappingDepartureWindow(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, corridorWKT, withWindow(
		time.Date(2026, time.July, 30, 17, 0, 0, 0, time.UTC),
		time.Date(2026, time.July, 30, 18, 0, 0, 0, time.UTC),
	))

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	if len(got) != 0 {
		t.Fatalf("an evening trip must not match a morning request, got %+v", got)
	}
}

func TestGrossMatchRejectsMutedDrivers(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, corridorWKT)
	if _, err := f.pool.Exec(context.Background(),
		`UPDATE driver_profiles SET notifications_muted = true WHERE user_id = $1`, f.driverID); err != nil {
		t.Fatalf("muting driver: %v", err)
	}

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}

	if len(got) != 0 {
		t.Fatalf("a muted driver must not be surfaced, got %+v", got)
	}
}

// The gross filter is the only thing standing between a request and a fan-out
// of expensive OSRM calls, so it must be index-backed rather than a seq scan.
func TestGrossMatchUsesTheGeographyGISTIndex(t *testing.T) {
	f := setup(t)
	ctx := context.Background()

	// Enough dispersed routes that an index path is meaningful.
	for i := range 300 {
		lon := 25.4 + float64(i%100)*0.01
		lat := 40.4 + float64(i/100)*0.05
		f.addOccurrence(t, wktLine(lon, lat, lon+0.2, lat))
	}
	f.addOccurrence(t, corridorWKT)
	// Every table the query touches, users included. A table with no statistics
	// is guessed at, and one bad guess is enough to move the join order off the
	// spatial index and turn this test into a mystery about the planner rather
	// than a statement about the query.
	if _, err := f.pool.Exec(ctx,
		`ANALYZE route_templates; ANALYZE trip_occurrences; ANALYZE driver_profiles; ANALYZE users`); err != nil {
		t.Fatalf("ANALYZE: %v", err)
	}

	plan, err := match.ExplainGross(ctx, f.pool, query())
	if err != nil {
		t.Fatalf("ExplainGross: %v", err)
	}

	// Assert on the plan's structure, not on cost estimates or text formatting,
	// so the test does not break on a planner tweak.
	if !planUsesIndex(plan, "trip_occurrences_geog_gist") {
		pretty, _ := json.MarshalIndent(plan, "", "  ")
		t.Fatalf("the gross match did not use trip_occurrences_geog_gist; plan was:\n%s", pretty)
	}
}

// planUsesIndex walks an EXPLAIN (FORMAT JSON) tree looking for an index scan
// naming the given index.
func planUsesIndex(node any, indexName string) bool {
	switch n := node.(type) {
	case []any:
		for _, child := range n {
			if planUsesIndex(child, indexName) {
				return true
			}
		}
	case map[string]any:
		if name, ok := n["Index Name"].(string); ok && name == indexName {
			if nodeType, ok := n["Node Type"].(string); ok && strings.Contains(nodeType, "Index") {
				return true
			}
		}
		for _, child := range n {
			if planUsesIndex(child, indexName) {
				return true
			}
		}
	}
	return false
}

func wktLine(lon1, lat1, lon2, lat2 float64) string {
	return "LINESTRING(" +
		ftoa(lon1) + " " + ftoa(lat1) + ", " +
		ftoa(lon2) + " " + ftoa(lat2) + ")"
}

func ftoa(f float64) string {
	b, _ := json.Marshal(f)
	return string(b)
}

// A driver who said they will take a cabin bag is not asked about a bicycle.
// They would say no, and both of them would have spent the exchange finding
// that out.
func TestABicycleDoesNotReachADriverWhoSaidCabinBagsOnly(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, corridorWKT)
	ctx := context.Background()

	if _, err := f.pool.Exec(ctx,
		`UPDATE trip_occurrences SET luggage = 'cabin'`); err != nil {
		t.Fatalf("setting the allowance: %v", err)
	}

	q := query()
	q.Luggage = domain.LuggageBulky
	got, err := match.Gross(ctx, f.pool, q)
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}
	if len(got) != 0 {
		t.Errorf("%d drivers offered for a bicycle they will not take", len(got))
	}

	// And the same driver is still there for somebody with a cabin bag.
	q.Luggage = domain.LuggageCabin
	got, err = match.Gross(ctx, f.pool, q)
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}
	if len(got) == 0 {
		t.Error("a cabin bag was refused by a driver who takes cabin bags")
	}
}

// A request that says nothing about luggage is somebody with a bag they can
// hold, which is most people. The alternative — treating silence as a bicycle —
// would empty the results of every request that did not think to mention it.
func TestARequestThatSaysNothingAboutLuggageIsStillMatched(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, corridorWKT)
	ctx := context.Background()

	// A driver taking nothing, which is the strictest case: if silence still
	// matches here, it matches everywhere.
	if _, err := f.pool.Exec(ctx,
		`UPDATE trip_occurrences SET luggage = 'none', luggage_capacity = 0`); err != nil {
		t.Fatalf("setting the allowance: %v", err)
	}

	got, err := match.Gross(ctx, f.pool, query()) // Luggage left unset
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}
	if len(got) == 0 {
		t.Error("a request with no luggage stated matched nobody")
	}
}

// Every level against every level, in the database rather than in Go.
//
// The comparison is `o.luggage >= $9::luggage_size`, and it is right only
// because the column is a Postgres enum, whose ordering is the order the values
// were declared. As text the same expression would sort alphabetically —
// bulky < cabin < none < suitcase — which is not a size order at all and would
// have let a bicycle through to a driver who takes nothing.
func TestLuggageIsComparedBySizeAndNotAlphabetically(t *testing.T) {
	ctx := context.Background()
	sizes := []domain.Luggage{
		domain.LuggageNone, domain.LuggageCabin, domain.LuggageSuitcase, domain.LuggageBulky,
	}

	for _, takes := range sizes {
		for _, brings := range sizes {
			t.Run(string(takes)+"/"+string(brings), func(t *testing.T) {
				f := setup(t)
				f.addOccurrence(t, corridorWKT)
				// The capacity moves with the size: 'none' means no places at
				// all, and anything else means enough places not to be what
				// this test is measuring.
				capacity := 4
				if takes == domain.LuggageNone {
					capacity = 0
				}
				if _, err := f.pool.Exec(ctx,
					`UPDATE trip_occurrences SET luggage = $1::luggage_size, luggage_capacity = $2`,
					string(takes), capacity); err != nil {
					t.Fatalf("setting the allowance: %v", err)
				}

				q := query()
				q.Luggage = brings
				got, err := match.Gross(ctx, f.pool, q)
				if err != nil {
					t.Fatalf("Gross: %v", err)
				}

				matched := len(got) > 0
				if want := takes.Fits(brings); matched != want {
					t.Errorf("a driver taking %s asked about %s: matched = %v, want %v",
						takes, brings, matched, want)
				}
			})
		}
	}
}

// A driver whose road crosses itself is still a driver going the passenger's
// way. ST_LineLocatePoint returns the earliest position of minimum distance on
// such a line rather than failing, so the ordering check and the shared-distance
// floor still mean what they say; only a pin sitting within metres of the
// crossing itself is ambiguous, and there the two candidate positions are half
// a kilometre apart on the corridor that provoked this.
func TestGrossMatchAcceptsARouteThatCrossesItself(t *testing.T) {
	f := setup(t)

	var simple bool
	if err := f.pool.QueryRow(context.Background(),
		`SELECT ST_IsSimple(ST_GeomFromText($1, 4326))`, selfCrossingCorridorWKT).Scan(&simple); err != nil {
		t.Fatalf("checking the fixture: %v", err)
	}
	if simple {
		t.Fatalf("the fixture %s does not cross itself", selfCrossingCorridorWKT)
	}

	f.addOccurrence(t, selfCrossingCorridorWKT)

	got, err := match.Gross(context.Background(), f.pool, query())
	if err != nil {
		t.Fatalf("Gross: %v", err)
	}
	if len(got) != 1 {
		t.Fatalf("got %d candidates, want 1: %+v", len(got), got)
	}

	// Exact, not merely ordered. "The fractions look sane" would pass just as
	// well with the pickup placed on the wrong pass of the crossing, which is
	// the one thing this route can get wrong.
	//
	// The numbers are geodesic, not planar, and that is not an accident of
	// arithmetic — it is an accident of type inference. $1 reaches the query
	// first as $1::geography inside the ST_DWithin, so PostgreSQL infers the
	// parameter as geography, and ST_ClosestPoint and ST_LineLocatePoint then
	// resolve to their geography overloads with route_geom cast to match. The
	// fractions are therefore fractions of the line's length on the spheroid,
	// which is the same quantity route_km is in and is why multiplying them
	// together gives kilometres that mean anything.
	//
	// Planar would put the pickup at 0.02/0.30 = 0.0667 rather than 0.0627 —
	// six percent of the corridor. If this test starts failing with those
	// values, somebody moved the ST_DWithin and the whole matcher quietly went
	// flat-earth.
	const (
		wantOrigin = 0.0626937
		wantDest   = 0.9373058
		tolerance  = 1e-7
	)
	if math.Abs(got[0].FractionOrigin-wantOrigin) > tolerance {
		t.Errorf("pickup fraction %v, want %v", got[0].FractionOrigin, wantOrigin)
	}
	if math.Abs(got[0].FractionDest-wantDest) > tolerance {
		t.Errorf("dropoff fraction %v, want %v", got[0].FractionDest, wantDest)
	}
	// The occurrence is 17 km long, so the shared stretch is all but the two
	// ends the passenger is not on.
	if want := (wantDest - wantOrigin) * 17.0; math.Abs(got[0].SharedKm-want) > 1e-5 {
		t.Errorf("shared %v km, want %v", got[0].SharedKm, want)
	}
}

// The searches filter on MaxNotifyRadiusM before the driver's own radius. A
// schema that allowed a wider one would silently drop those drivers.
func TestNoDriverCanAskForARadiusWiderThanTheSearchReads(t *testing.T) {
	f := setup(t)
	f.addOccurrence(t, "LINESTRING(22.90 40.60, 23.00 40.60)")
	_, err := f.pool.Exec(context.Background(),
		`UPDATE driver_profiles SET notify_radius_km = $1::numeric / 1000 + 0.1`, match.MaxNotifyRadiusM)
	var pgErr *pgconn.PgError
	if !errors.As(err, &pgErr) || pgErr.Code != "23514" {
		t.Fatalf("a radius wider than MaxNotifyRadiusM: want a check violation, got %v", err)
	}
}
