package store_test

import (
	"context"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/store"
	"carpool/internal/store/testdb"
)

// The home screen reads once and everything on it comes from that one read: the
// next trip, what is waiting on the user, and the request they are waiting on.
// The tests use the same world as the request-status ones.

// user is one more account, with a phone of its own.
func (w *statusWorld) user(phone, name string) uuid.UUID {
	w.t.Helper()
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO users (date_of_birth, phone, name, home_region_id)
		VALUES (DATE '1990-01-01', $1, $2, (SELECT id FROM regions LIMIT 1)) RETURNING id`,
		phone, name).Scan(&id))
	return id
}

// driverTemplate makes somebody a driver with a route of their own, and returns
// the route.
func (w *statusWorld) driverTemplate(driver uuid.UUID) uuid.UUID {
	w.t.Helper()
	ctx := context.Background()
	_, err := w.pool.Exec(ctx, `INSERT INTO driver_profiles (user_id, car_model, car_color, car_plate)
		VALUES ($1, 'Seat Ibiza', 'Λευκό', 'ΖΗΘ-5678')`, driver)
	w.must(err)
	car := testdb.DefaultCar(w.t, w.pool, driver)
	var id uuid.UUID
	w.must(w.pool.QueryRow(ctx, `INSERT INTO route_templates
		(driver_id, vehicle_id, origin, destination, origin_label, destination_label,
		 route_geom, route_km, route_min, osrm_data_version)
		VALUES ($1, $2, ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		        ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326), 'Έβρος', 'Ροδόπη',
		        ST_SetSRID(ST_GeomFromText('LINESTRING(25.87 40.85, 26.17 40.90)'), 4326),
		        28.6, 25, 'test')
		RETURNING id`, driver, car).Scan(&id))
	return id
}

// departureOn is a departure of the given route.
func (w *statusWorld) departureOn(template uuid.UUID, status string, departs time.Time) uuid.UUID {
	w.t.Helper()
	w.days++
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO trip_occurrences (
			template_id, vehicle_id, service_date, depart_earliest, depart_latest,
			seats_total, seats_free, status, template_revision, route_geom, route_km, route_min, pricing_mode)
		VALUES ($1, (SELECT vehicle_id FROM route_templates WHERE id = $1),
		        DATE '2026-12-14' + $2::int, $3, $4, 3, 3, $5, 1,
		        ST_SetSRID(ST_GeomFromText('LINESTRING(25.87 40.85, 26.17 40.90)'), 4326),
		        28.6, 25, 'formula')
		RETURNING id`, template, w.days, departs, departs.Add(30*time.Minute), status).Scan(&id))
	return id
}

// requestFor is a request of somebody's, with its labels.
func (w *statusWorld) requestFor(passenger uuid.UUID, status, origin, destination string,
	windowStart, windowEnd time.Time,
) uuid.UUID {
	w.t.Helper()
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO ride_requests (passenger_id, origin, destination, origin_label, destination_label,
		                           window_start, window_end, seats, kind, status)
		VALUES ($1, ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		            ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326),
		        $2, $3, $4, $5, 1, 'open', $6)
		RETURNING id`, passenger, origin, destination, windowStart, windowEnd, status).Scan(&id))
	return id
}

// askFor is an ask for a request, with the pickup and drop-off it
// would agree.
func (w *statusWorld) askFor(request, occurrence uuid.UUID, status, offeredBy string, expires time.Time,
	pickup, dropoff [2]float64,
) uuid.UUID {
	w.t.Helper()
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km,
		                  pickup_point, dropoff_point, suggested_price_eur,
		                  itinerary_version, status, expires_at, offered_by)
		VALUES ($1, $2, 4, 3.0,
		        ST_SetSRID(ST_MakePoint($6, $7), 4326),
		        ST_SetSRID(ST_MakePoint($8, $9), 4326),
		        2.50, 1, $3, $4, $5)
		RETURNING id`, request, occurrence, status, expires, offeredBy,
		pickup[0], pickup[1], dropoff[0], dropoff[1]).Scan(&id))
	return id
}

// Points on the route's line, at a given share of the way along it.
func onRoute(share float64) [2]float64 {
	return [2]float64{25.87 + 0.30*share, 40.85 + 0.05*share}
}

// bookFor agrees a request on a departure the way Accept leaves it, with the
// pickup and drop-off the ask carried.
func (w *statusWorld) bookFor(passenger, request, occurrence uuid.UUID, status string,
	pickup, dropoff [2]float64, seats int, price float64,
) uuid.UUID {
	w.t.Helper()
	askID := w.askFor(request, occurrence, "accepted", "matcher", statusNow.Add(-time.Hour), pickup, dropoff)
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur,
		                      pickup_point, dropoff_point, status, created_at)
		VALUES ($1, $2, $3, $4, $5, $6,
		        ST_SetSRID(ST_MakePoint($7, $8), 4326),
		        ST_SetSRID(ST_MakePoint($9, $10), 4326), $11, $12)
		RETURNING id`, occurrence, request, passenger, askID, seats, price,
		pickup[0], pickup[1], dropoff[0], dropoff[1], status, statusNow.Add(-time.Hour)).Scan(&id))
	w.must(w.exec(`UPDATE trip_occurrences SET seats_free = seats_free - $2 WHERE id = $1`, occurrence, seats))
	return id
}

func (w *statusWorld) exec(sql string, args ...any) error {
	_, err := w.pool.Exec(context.Background(), sql, args...)
	return err
}

func (w *statusWorld) home(user uuid.UUID) store.Home {
	w.t.Helper()
	got, err := store.LoadHome(context.Background(), w.pool, user, statusNow)
	if err != nil {
		w.t.Fatalf("LoadHome: %v", err)
	}
	return got
}

func sameInstant(t *testing.T, what string, got *time.Time, want time.Time) {
	t.Helper()
	if got == nil {
		t.Errorf("%s = nil, want %s", what, want)
		return
	}
	if d := got.Sub(want); d < -time.Second || d > time.Second {
		t.Errorf("%s = %s, want %s", what, got, want)
	}
}

// Nothing booked, nothing asked, nothing waiting: three empty answers, not an
// error and not nulls where lists belong.
func TestHomeEmpty(t *testing.T) {
	w := newStatusWorld(t)
	got := w.home(w.passenger)

	if got.User.ID != w.passenger || got.User.Name != "Επιβάτης" {
		t.Errorf("user = %+v", got.User)
	}
	if !got.ServerTime.Equal(statusNow) {
		t.Errorf("server_time = %s, want %s", got.ServerTime, statusNow)
	}
	if got.NextTrip != nil || got.OpenRequest != nil {
		t.Errorf("home = %+v, want no trip and no request", got)
	}
	if got.PendingActions == nil || len(got.PendingActions) != 0 {
		t.Errorf("pending actions = %#v, want an empty list", got.PendingActions)
	}
}

// A seat is agreed: the passenger's own stop, the driver, the car and the price
// are the passenger's own booking's.
func TestHomePassengerBooked(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	req := w.requestFor(w.passenger, "matched", "Αλεξανδρούπολη · Λιμάνι", "Κομοτηνή · Κέντρο",
		statusNow.Add(12*time.Hour), statusNow.Add(16*time.Hour))
	booking := w.bookFor(w.passenger, req, occ, "confirmed", onRoute(0.5), onRoute(0.9), 1, 2.37)

	got := w.home(w.passenger)
	trip := got.NextTrip
	if trip == nil {
		t.Fatalf("no next trip: %+v", got)
	}
	if trip.OccurrenceID != occ || trip.Role != store.RolePassenger || trip.Status != "matched" {
		t.Errorf("trip = %+v, want passenger / matched on %s", trip, occ)
	}
	if trip.RequestID == nil || *trip.RequestID != req || trip.BookingID == nil || *trip.BookingID != booking {
		t.Errorf("request %v booking %v, want %s %s", trip.RequestID, trip.BookingID, req, booking)
	}
	if !trip.DepartEarliest.Equal(w.tomorrow()) || !trip.DepartLatest.Equal(w.tomorrow().Add(30*time.Minute)) {
		t.Errorf("departure %s - %s", trip.DepartEarliest, trip.DepartLatest)
	}
	// Half way along 25 minutes.
	sameInstant(t, "pickup_at", trip.PickupAt, w.tomorrow().Add(12*time.Minute+30*time.Second))
	if trip.PickupLabel != "Αλεξανδρούπολη · Λιμάνι" || trip.DestinationLabel != "Κομοτηνή · Κέντρο" {
		t.Errorf("labels = %q → %q, want the request's", trip.PickupLabel, trip.DestinationLabel)
	}
	if trip.DriverName == nil || *trip.DriverName != "Οδηγός" || trip.CarModel == nil || *trip.CarModel != "Toyota Yaris" ||
		trip.CarColor != nil {
		t.Errorf("driver %v car %v %v", trip.DriverName, trip.CarModel, trip.CarColor)
	}
	if trip.Seats != 1 || trip.SeatsFree != 2 || trip.PassengerCount != 1 {
		t.Errorf("seats %d free %d passengers %d, want 1 2 1", trip.Seats, trip.SeatsFree, trip.PassengerCount)
	}
	if trip.PriceEUR == nil || *trip.PriceEUR != 2.37 || trip.ConfirmedByMe {
		t.Errorf("price %v confirmed %v, want 2.37 false", trip.PriceEUR, trip.ConfirmedByMe)
	}
	if got.OpenRequest != nil || len(got.PendingActions) != 0 {
		t.Errorf("request %+v actions %+v, want none", got.OpenRequest, got.PendingActions)
	}
}

// The driver has been asked. The trip is theirs, asking, with nobody aboard,
// and the question waits in pending actions.
func TestHomeDriverWithPendingAsk(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	req := w.openRequest("asking")
	ask := w.ask(req, occ, "pending", "matcher", statusNow.Add(25*time.Minute))

	got := w.home(w.driver)
	trip := got.NextTrip
	if trip == nil {
		t.Fatalf("no next trip: %+v", got)
	}
	if trip.OccurrenceID != occ || trip.Role != store.RoleDriver || trip.Status != "asking" {
		t.Errorf("trip = %+v, want driver / asking", trip)
	}
	if trip.RequestID != nil || trip.BookingID != nil || trip.PickupAt != nil || trip.PriceEUR != nil ||
		trip.DriverName != nil || trip.CarModel != nil || trip.CarColor != nil {
		t.Errorf("a driver's trip carries passenger-side fields: %+v", trip)
	}
	if trip.PickupLabel != "Από" || trip.DestinationLabel != "Προς" {
		t.Errorf("labels = %q → %q, want the route's", trip.PickupLabel, trip.DestinationLabel)
	}
	if trip.Seats != 3 || trip.SeatsFree != 3 || trip.PassengerCount != 0 || trip.ConfirmedByMe {
		t.Errorf("seats %d free %d passengers %d confirmed %v", trip.Seats, trip.SeatsFree, trip.PassengerCount, trip.ConfirmedByMe)
	}
	if len(got.PendingActions) != 1 {
		t.Fatalf("pending actions = %+v, want one", got.PendingActions)
	}
	a := got.PendingActions[0]
	if a.ID != ask || a.OccurrenceID != occ || a.PassengerName != "Επιβάτης" || a.Seats != 1 ||
		!a.ExpiresAt.Equal(statusNow.Add(25*time.Minute)) {
		t.Errorf("action = %+v", a)
	}
	if got.OpenRequest != nil {
		t.Errorf("the driver has no request of their own: %+v", got.OpenRequest)
	}
}

// Asks that are not the driver's to answer are not listed: a seat they offered
// themselves, an answered one, a lapsed one that the sweeper has not moved, and
// somebody else's.
func TestHomePendingActionsAreOnlyWhatAwaitsTheDriver(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	live := w.ask(w.openRequest("asking"), occ, "pending", "matcher", statusNow.Add(20*time.Minute))
	w.ask(w.openRequest("asking"), occ, "pending", "driver", statusNow.Add(20*time.Minute))
	w.ask(w.openRequest("asking"), occ, "pending", "matcher", statusNow.Add(-time.Minute))
	w.ask(w.openRequest("asking"), occ, "declined", "matcher", statusNow.Add(20*time.Minute))
	sooner := w.ask(w.openRequest("asking"), occ, "pending", "matcher", statusNow.Add(10*time.Minute))

	got := w.home(w.driver)
	if len(got.PendingActions) != 2 || got.PendingActions[0].ID != sooner || got.PendingActions[1].ID != live {
		t.Fatalf("actions = %+v, want the two live ones, soonest first", got.PendingActions)
	}
	if other := w.home(w.passenger); len(other.PendingActions) != 0 {
		t.Errorf("a passenger sees the driver's questions: %+v", other.PendingActions)
	}
}

// Every ask waiting on the driver stays on the home: a cap drops the later
// ones silently and leaves the driver with no way to reach them.
func TestHomePendingActionsHasNoCap(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	const total = 21
	want := make([]uuid.UUID, total)
	for i := range want {
		req := w.openRequest("asking")
		want[i] = w.ask(req, occ, "pending", "matcher", statusNow.Add(time.Duration(i+1)*time.Minute))
	}

	got := w.home(w.driver)
	if len(got.PendingActions) != total {
		t.Fatalf("pending actions = %d, want all %d", len(got.PendingActions), total)
	}
	for i, a := range got.PendingActions {
		if a.ID != want[i] {
			t.Errorf("action %d = %s, want %s", i, a.ID, want[i])
		}
	}
}

// The driver already has a passenger and a second ask arrives: the trip stays
// matched, the ask is an action, and the pickup is the passenger's stop.
func TestHomeDriverWithPassengerAndPendingAsk(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	req := w.requestFor(w.passenger, "matched", "Αλεξανδρούπολη · Λιμάνι", "Κομοτηνή · Κέντρο",
		statusNow.Add(12*time.Hour), statusNow.Add(16*time.Hour))
	w.bookFor(w.passenger, req, occ, "confirmed", onRoute(0.2), onRoute(0.9), 1, 2.37)
	w.ask(w.openRequest("asking"), occ, "pending", "matcher", statusNow.Add(25*time.Minute))

	got := w.home(w.driver)
	trip := got.NextTrip
	if trip == nil || trip.Status != "matched" || trip.PassengerCount != 1 || trip.SeatsFree != 2 {
		t.Fatalf("trip = %+v, want matched with one passenger", trip)
	}
	sameInstant(t, "pickup_at", trip.PickupAt, w.tomorrow().Add(5*time.Minute))
	if trip.PickupLabel != "Αλεξανδρούπολη · Λιμάνι" {
		t.Errorf("pickup label = %q, want the passenger's stop", trip.PickupLabel)
	}
	if len(got.PendingActions) != 1 {
		t.Errorf("actions = %+v, want the second ask", got.PendingActions)
	}
}

// Somebody who drives and also rides gets whichever trip is first.
func TestHomeBothRoles(t *testing.T) {
	w := newStatusWorld(t)
	own := w.driverTemplate(w.passenger)
	theirs := w.occurrence("scheduled", w.tomorrow()) // the driver's, at +14h
	req := w.requestFor(w.passenger, "matched", "Αλεξανδρούπολη", "Κομοτηνή",
		statusNow.Add(12*time.Hour), statusNow.Add(16*time.Hour))
	w.bookFor(w.passenger, req, theirs, "confirmed", onRoute(0.5), onRoute(0.9), 1, 2.37)

	earlierOwn := w.departureOn(own, "scheduled", w.tomorrow().Add(-4*time.Hour))
	got := w.home(w.passenger)
	if got.NextTrip == nil || got.NextTrip.OccurrenceID != earlierOwn || got.NextTrip.Role != store.RoleDriver ||
		got.NextTrip.Status != "open" {
		t.Fatalf("next trip = %+v, want the earlier one, driving, open", got.NextTrip)
	}

	w.must(w.exec(`DELETE FROM trip_occurrences WHERE id = $1`, earlierOwn))
	w.departureOn(own, "scheduled", w.tomorrow().Add(4*time.Hour))
	got = w.home(w.passenger)
	if got.NextTrip == nil || got.NextTrip.OccurrenceID != theirs || got.NextTrip.Role != store.RolePassenger {
		t.Fatalf("next trip = %+v, want the earlier one, riding", got.NextTrip)
	}
}

// Several requests: the one whose window opens first is the one shown. A window
// that has closed, an ask that lapsed and one answered are each read as what
// they are now.
func TestHomeSeveralRequests(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	w.request("open", statusNow.Add(3*time.Hour), statusNow.Add(5*time.Hour))
	sooner := w.request("open", statusNow.Add(time.Hour), statusNow.Add(3*time.Hour))
	w.request("open", statusNow.Add(-3*time.Hour), statusNow.Add(-time.Hour)) // window closed
	w.request("cancelled", statusNow.Add(30*time.Minute), statusNow.Add(2*time.Hour))

	got := w.home(w.passenger)
	if got.OpenRequest == nil || got.OpenRequest.ID != sooner || got.OpenRequest.Status != "open" {
		t.Fatalf("open request = %+v, want %s open", got.OpenRequest, sooner)
	}

	// The earlier one is now being asked: it is still the one shown, asking.
	w.ask(sooner, occ, "pending", "matcher", statusNow.Add(25*time.Minute))
	got = w.home(w.passenger)
	if got.OpenRequest == nil || got.OpenRequest.ID != sooner || got.OpenRequest.Status != "asking" ||
		got.OpenRequest.AskExpiresAt == nil || !got.OpenRequest.AskExpiresAt.Equal(statusNow.Add(25*time.Minute)) {
		t.Fatalf("open request = %+v, want %s asking until +25m", got.OpenRequest, sooner)
	}
	if got.NextTrip != nil {
		t.Errorf("waiting is not a trip: %+v", got.NextTrip)
	}

	// Its ask lapses with the window still open: back to open, not asking.
	w.must(w.exec(`UPDATE asks SET expires_at = $2 WHERE request_id = $1`, sooner, statusNow.Add(-time.Minute)))
	got = w.home(w.passenger)
	if got.OpenRequest == nil || got.OpenRequest.Status != "open" || got.OpenRequest.AskExpiresAt != nil {
		t.Fatalf("open request after the ask lapsed = %+v, want open", got.OpenRequest)
	}
}

// A seat and a search at once are both shown.
func TestHomeBookedAndStillWaiting(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	booked := w.requestFor(w.passenger, "matched", "Α", "Β", statusNow.Add(12*time.Hour), statusNow.Add(16*time.Hour))
	w.bookFor(w.passenger, booked, occ, "confirmed", onRoute(0.5), onRoute(0.9), 1, 2.37)
	waiting := w.openRequest("open")

	got := w.home(w.passenger)
	if got.NextTrip == nil || got.NextTrip.Status != "matched" {
		t.Errorf("next trip = %+v, want matched", got.NextTrip)
	}
	if got.OpenRequest == nil || got.OpenRequest.ID != waiting {
		t.Errorf("open request = %+v, want %s", got.OpenRequest, waiting)
	}
}

// A seat from a standing arrangement has no request and no ask. The home still
// shows it, from the departure alone.
func TestHomeOldBookingWithoutRequestID(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	var arrangement, booking uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO standing_arrangements
		(template_id, passenger_id, weekday, seats, pickup_point, dropoff_point, price_eur, until_date)
		VALUES ($1, $2, 2, 1, ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		        ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326), 3.20, DATE '2027-01-01')
		RETURNING id`, w.template, w.passenger).Scan(&arrangement))
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO bookings (occurrence_id, passenger_id, arrangement_id, seats, price_eur,
		                      pickup_point, dropoff_point, status)
		VALUES ($1, $2, $3, 1, 3.20, ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		        ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326), 'confirmed')
		RETURNING id`, occ, w.passenger, arrangement).Scan(&booking))

	got := w.home(w.passenger)
	trip := got.NextTrip
	if trip == nil || trip.OccurrenceID != occ || trip.Status != "matched" || trip.Role != store.RolePassenger {
		t.Fatalf("next trip = %+v, want matched on %s", trip, occ)
	}
	if trip.RequestID != nil || trip.BookingID == nil || *trip.BookingID != booking {
		t.Errorf("request %v booking %v, want no request and %s", trip.RequestID, trip.BookingID, booking)
	}
	if trip.PickupLabel != "Από" || trip.DestinationLabel != "Προς" {
		t.Errorf("labels = %q → %q, want the route's", trip.PickupLabel, trip.DestinationLabel)
	}
	sameInstant(t, "pickup_at", trip.PickupAt, w.tomorrow())
	if trip.PriceEUR == nil || *trip.PriceEUR != 3.20 {
		t.Errorf("price = %v, want 3.20", trip.PriceEUR)
	}
}

// The passenger confirmed and the driver has not: the trip is theirs, completed,
// and confirmed by them.
func TestHomePassengerCompleted(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", statusNow.Add(-30*time.Minute))
	req := w.requestFor(w.passenger, "matched", "Α", "Β", statusNow.Add(-2*time.Hour), statusNow.Add(time.Hour))
	w.bookFor(w.passenger, req, occ, "completed", onRoute(0.5), onRoute(0.9), 1, 2.37)
	w.must(w.exec(`UPDATE bookings SET passenger_confirmed = true WHERE passenger_id = $1`, w.passenger))

	got := w.home(w.passenger)
	if got.NextTrip == nil || got.NextTrip.Status != "completed" || !got.NextTrip.ConfirmedByMe {
		t.Fatalf("next trip = %+v, want completed and confirmed by me", got.NextTrip)
	}
}

// The scenario the app's six calls could not survive: a driver accepts while the
// home is being read. Whatever moment the accept lands, the answer is wholly
// from before it (a request being asked, no trip) or wholly from after it (a
// trip, nothing being asked) and never the empty screen in between.
//
// The accept is committed from a second connection at the start of the n-th
// statement of the read, for every n the read has.
func TestHomeReturnsConsistentBookingSnapshot(t *testing.T) {
	w := newStatusWorld(t)

	cfg, err := pgxpool.ParseConfig(w.pool.Config().ConnString())
	if err != nil {
		t.Fatal(err)
	}
	accept := func(ask, request, occurrence, passenger uuid.UUID) {
		ctx := context.Background()
		tx, err := w.pool.Begin(ctx)
		if err != nil {
			t.Error(err)
			return
		}
		defer func() { _ = tx.Rollback(ctx) }()
		for _, stmt := range []struct {
			sql  string
			args []any
		}{
			{`UPDATE asks SET status = 'accepted' WHERE id = $1`, []any{ask}},
			{`INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur,
			                        pickup_point, dropoff_point, status)
			  VALUES ($1, $2, $3, $4, 1, 2.50, ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
			          ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326), 'confirmed')`,
				[]any{occurrence, request, passenger, ask}},
			{`UPDATE ride_requests SET status = 'matched' WHERE id = $1`, []any{request}},
			{`UPDATE trip_occurrences SET seats_free = seats_free - 1 WHERE id = $1`, []any{occurrence}},
		} {
			if _, err := tx.Exec(ctx, stmt.sql, stmt.args...); err != nil {
				t.Errorf("accepting: %v", err)
				return
			}
		}
		if err := tx.Commit(ctx); err != nil {
			t.Errorf("accepting: %v", err)
		}
	}

	type scene struct {
		reader                 uuid.UUID
		ask, request, occ, who uuid.UUID
	}
	// Each scene is a driver's departure with one passenger asking for it. Every
	// scene departs earlier than the last, so it is the driver's next trip.
	scenes := 0
	seed := func(side string) scene {
		scenes++
		occ := w.occurrence("scheduled", w.tomorrow().Add(-time.Duration(scenes)*time.Minute))
		who := w.user(fmt.Sprintf("+30691000%04d", scenes), "Επιβάτης")
		req := w.requestFor(who, "asking", "Α", "Β", statusNow.Add(time.Hour), statusNow.Add(3*time.Hour))
		ask := w.ask(req, occ, "pending", "matcher", statusNow.Add(25*time.Minute))
		s := scene{ask: ask, request: req, occ: occ, who: who, reader: who}
		if side == "driver" {
			s.reader = w.driver
		}
		return s
	}

	mixedSightings, steps := 0, 0
	sawSnapshotHold := false
	for k := 1; k <= 40; k++ {
		anyFired := false
		for _, side := range []string{"passenger", "driver"} {
			s := seed(side)
			fired := false
			tracer := &nthStatement{at: k, fire: func() {
				fired = true
				accept(s.ask, s.request, s.occ, s.who)
			}}
			cfg.ConnConfig.Tracer = tracer
			reader, err := pgxpool.NewWithConfig(context.Background(), cfg)
			if err != nil {
				t.Fatal(err)
			}
			got, err := store.LoadHome(context.Background(), reader, s.reader, statusNow)
			reader.Close()
			if err != nil {
				t.Fatalf("k=%d %s: LoadHome: %v", k, side, err)
			}
			if !fired {
				// The read was shorter than k statements. Settle the scene so its
				// ask does not wait on the driver in the next one.
				accept(s.ask, s.request, s.occ, s.who)
				continue
			}
			anyFired = true
			steps = k

			var before, after bool
			switch side {
			case "passenger":
				before = got.NextTrip == nil && got.OpenRequest != nil && got.OpenRequest.Status == "asking"
				after = got.NextTrip != nil && got.NextTrip.OccurrenceID == s.occ && got.NextTrip.Status == "matched" &&
					got.OpenRequest == nil
			case "driver":
				before = got.NextTrip != nil && got.NextTrip.OccurrenceID == s.occ && got.NextTrip.Status == "asking" &&
					got.NextTrip.PassengerCount == 0 && len(got.PendingActions) == 1
				after = got.NextTrip != nil && got.NextTrip.OccurrenceID == s.occ && got.NextTrip.Status == "matched" &&
					got.NextTrip.PassengerCount == 1 && len(got.PendingActions) == 0
			}
			if before == after {
				mixedSightings++
				t.Errorf("k=%d %s: the read mixes before and after the accept: next=%+v request=%+v actions=%d",
					k, side, got.NextTrip, got.OpenRequest, len(got.PendingActions))
			}
			if before && k > 2 {
				sawSnapshotHold = true
			}
		}
		if !anyFired {
			break
		}
	}
	if steps < 3 {
		t.Fatalf("the read had only %d statements; the test did not interleave anything", steps)
	}
	if !sawSnapshotHold {
		t.Errorf("no accept landed in the middle of a read and was kept out of it")
	}
}

// nthStatement runs fire once, as the n-th statement of a connection starts.
type nthStatement struct {
	mu   sync.Mutex
	n    int
	at   int
	fire func()
}

func (s *nthStatement) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	s.mu.Lock()
	s.n++
	hit := s.n == s.at
	s.mu.Unlock()
	if hit {
		s.fire()
	}
	return ctx
}

func (s *nthStatement) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

// The driver's trip, the passenger's trip and the home all say the same thing
// about where and when a passenger is picked up, and nobody is told where
// another passenger waits.
func TestScheduledPickupMatchesBothParticipants(t *testing.T) {
	w := newStatusWorld(t)
	second := w.user("+306900000303", "Δεύτερη")
	occ := w.occurrence("scheduled", w.tomorrow())

	firstPickup, firstDrop := onRoute(0.2), onRoute(0.9)
	secondPickup, secondDrop := onRoute(0.6), onRoute(1.0)
	r1 := w.requestFor(w.passenger, "matched", "Μέστη πλατεία", "Κομοτηνή σταθμός",
		statusNow.Add(12*time.Hour), statusNow.Add(16*time.Hour))
	r2 := w.requestFor(second, "matched", "Λιμάνι", "Κέντρο",
		statusNow.Add(12*time.Hour), statusNow.Add(16*time.Hour))
	w.bookFor(w.passenger, r1, occ, "confirmed", firstPickup, firstDrop, 1, 2.37)
	w.bookFor(second, r2, occ, "confirmed", secondPickup, secondDrop, 2, 1.80)

	ctx := context.Background()
	trip := func(user uuid.UUID) store.TripDetail {
		t.Helper()
		d, err := store.GetTrip(ctx, w.pool, occ, user, statusNow)
		if err != nil {
			t.Fatalf("GetTrip: %v", err)
		}
		return d
	}
	pickupOf := func(d store.TripDetail, user uuid.UUID) store.TripStop {
		t.Helper()
		for _, s := range d.Stops {
			if s.Kind == "pickup" && s.PassengerID != nil && *s.PassengerID == user {
				return s
			}
		}
		t.Fatalf("no pickup of %s in %+v", user, d.Stops)
		return store.TripStop{}
	}
	mine := func(d store.TripDetail) store.TripStop {
		t.Helper()
		for _, s := range d.Stops {
			if s.Kind == "pickup" && s.Mine {
				return s
			}
		}
		t.Fatalf("no own pickup in %+v", d.Stops)
		return store.TripStop{}
	}

	driverView := trip(w.driver)
	for _, c := range []struct {
		name   string
		user   uuid.UUID
		pickup [2]float64
		share  float64
		label  string
	}{
		{"first passenger", w.passenger, firstPickup, 0.2, "Μέστη πλατεία"},
		{"second passenger", second, secondPickup, 0.6, "Λιμάνι"},
	} {
		want := pickupOf(driverView, c.user)
		if want.Point == nil || want.At == nil {
			t.Fatalf("%s: the driver's view has no point or time: %+v", c.name, want)
		}
		sameInstant(t, c.name+": the stop's time on the route", want.At,
			w.tomorrow().Add(time.Duration(c.share*25*float64(time.Minute))))
		if d := *want.Point; d != c.pickup {
			t.Errorf("%s: the driver's view puts the pickup at %v, want %v", c.name, d, c.pickup)
		}

		own := mine(trip(c.user))
		if own.Point == nil || *own.Point != *want.Point || own.At == nil || !own.At.Equal(*want.At) {
			t.Errorf("%s: own view %v @ %v, driver's view %v @ %v", c.name, own.Point, own.At, want.Point, want.At)
		}

		home := w.home(c.user).NextTrip
		if home == nil || home.PickupAt == nil || !home.PickupAt.Equal(*want.At) {
			t.Errorf("%s: home pickup_at %v, trip view %v", c.name, home, want.At)
		}
		if home != nil && home.PickupLabel != c.label {
			t.Errorf("%s: home pickup label %q, want %q", c.name, home.PickupLabel, c.label)
		}
	}

	// The driver's home is the first pickup on the road, which is the first
	// passenger's.
	first := pickupOf(driverView, w.passenger)
	if home := w.home(w.driver).NextTrip; home == nil || home.PickupAt == nil || !home.PickupAt.Equal(*first.At) ||
		home.PickupLabel != "Μέστη πλατεία" || home.PassengerCount != 2 {
		t.Errorf("driver's home = %+v, want the first pickup at %v with two passengers", home, first.At)
	}

	// What a passenger is given of the other one's stop: nothing that places it.
	for _, user := range []uuid.UUID{w.passenger, second} {
		for _, s := range trip(user).Stops {
			if s.Mine {
				continue
			}
			if s.Point != nil || s.At != nil || s.Label != nil || s.Name != nil || s.PassengerID != nil {
				t.Errorf("a passenger is told about another's stop: %+v", s)
			}
		}
	}
}

// A drive that has begun times the pickup from the car. The home still gives
// the scheduled time: the trip's own `pickup_at` is the live estimate and says
// so by name.
func TestScheduledPickupIgnoresALiveDrive(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	req := w.requestFor(w.passenger, "matched", "Α", "Β", statusNow.Add(12*time.Hour), statusNow.Add(16*time.Hour))
	w.bookFor(w.passenger, req, occ, "confirmed", onRoute(0.4), onRoute(0.9), 1, 2.37)
	w.must(w.exec(`UPDATE trip_occurrences SET drive_set_at = $2 WHERE id = $1`, occ, statusNow))

	d, err := store.GetTrip(context.Background(), w.pool, occ, w.passenger, statusNow)
	if err != nil {
		t.Fatal(err)
	}
	var stop store.TripStop
	for _, s := range d.Stops {
		if s.Kind == "pickup" && s.Mine {
			stop = s
		}
	}
	home := w.home(w.passenger).NextTrip
	if home == nil || home.PickupAt == nil || stop.At == nil || !home.PickupAt.Equal(*stop.At) {
		t.Errorf("home pickup_at %v, scheduled stop %v", home, stop.At)
	}
}
