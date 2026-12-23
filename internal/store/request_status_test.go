package store_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/store"
	"carpool/internal/store/testdb"
)

// What a passenger's request is, said once, in the server. The tests below are
// the situations the app used to guess at: a booking for a similar trip, a
// driver who cancelled, a second driver who took over, an ask that lapsed but
// whose row nobody has swept yet.

var statusNow = time.Date(2026, 12, 13, 19, 0, 0, 0, time.UTC)

type statusWorld struct {
	t         *testing.T
	pool      *pgxpool.Pool
	passenger uuid.UUID
	driver    uuid.UUID
	template  uuid.UUID
	days      int
}

func newStatusWorld(t *testing.T) *statusWorld {
	t.Helper()
	ctx := context.Background()
	pool := testdb.Fresh(t)
	if err := store.Migrate(ctx, pool); err != nil {
		t.Fatalf("Migrate: %v", err)
	}
	w := &statusWorld{t: t, pool: pool}

	var region uuid.UUID
	w.must(pool.QueryRow(ctx, `INSERT INTO regions (name, boundary)
		VALUES ('Έβρος', ST_Multi(ST_GeomFromText('POLYGON((25 40, 27 40, 27 42, 25 42, 25 40))', 4326)))
		RETURNING id`).Scan(&region))
	w.must(pool.QueryRow(ctx, `INSERT INTO users (date_of_birth, phone, name, home_region_id)
		VALUES (DATE '1990-01-01', '+306900000301', 'Επιβάτης', $1) RETURNING id`, region).Scan(&w.passenger))
	w.must(pool.QueryRow(ctx, `INSERT INTO users (date_of_birth, phone, name, home_region_id)
		VALUES (DATE '1990-01-01', '+306900000302', 'Οδηγός', $1) RETURNING id`, region).Scan(&w.driver))
	_, err := pool.Exec(ctx, `INSERT INTO driver_profiles (user_id, car_model, car_plate)
		VALUES ($1, 'Toyota Yaris', 'ΑΒΓ-1234')`, w.driver)
	w.must(err)
	car := testdb.DefaultCar(t, pool, w.driver)
	w.must(pool.QueryRow(ctx, `INSERT INTO route_templates
		(driver_id, vehicle_id, origin, destination, origin_label, destination_label,
		 route_geom, route_km, route_min, osrm_data_version)
		VALUES ($1, $2, ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		        ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326), 'Από', 'Προς',
		        ST_SetSRID(ST_GeomFromText('LINESTRING(25.87 40.85, 26.17 40.90)'), 4326),
		        28.6, 25, 'test')
		RETURNING id`, w.driver, car).Scan(&w.template))
	return w
}

func (w *statusWorld) must(err error) {
	w.t.Helper()
	if err != nil {
		w.t.Fatal(err)
	}
}

// occurrence is one departure of the driver's route, on a day of its own.
func (w *statusWorld) occurrence(status string, departs time.Time) uuid.UUID {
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
		RETURNING id`, w.template, w.days, departs, departs.Add(30*time.Minute), status).Scan(&id))
	return id
}

// request is one of the passenger's requests; every one of them describes the
// same journey, which is what made the app's guessing wrong.
func (w *statusWorld) request(status string, windowStart, windowEnd time.Time) uuid.UUID {
	w.t.Helper()
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO ride_requests (passenger_id, origin, destination, origin_label, destination_label,
		                           window_start, window_end, seats, kind, status)
		VALUES ($1, ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		            ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326),
		        'Αλεξανδρούπολη', 'Κομοτηνή', $2, $3, 1, 'open', $4)
		RETURNING id`, w.passenger, windowStart, windowEnd, status).Scan(&id))
	return id
}

// openWindow is a window that has not closed at statusNow.
func (w *statusWorld) openRequest(status string) uuid.UUID {
	return w.request(status, statusNow.Add(time.Hour), statusNow.Add(3*time.Hour))
}

func (w *statusWorld) ask(request, occurrence uuid.UUID, status, offeredBy string, expires time.Time) uuid.UUID {
	w.t.Helper()
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km,
		                  pickup_point, dropoff_point, suggested_price_eur,
		                  itinerary_version, status, expires_at, offered_by)
		VALUES ($1, $2, 4, 3.0,
		        ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		        ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326),
		        2.50, 1, $3, $4, $5)
		RETURNING id`, request, occurrence, status, expires, offeredBy).Scan(&id))
	return id
}

// booking agrees the request on the occurrence, through an accepted ask, the
// way Accept leaves it.
func (w *statusWorld) booking(request, occurrence uuid.UUID, status string, created time.Time) uuid.UUID {
	w.t.Helper()
	askID := w.ask(request, occurrence, "accepted", "matcher", statusNow.Add(-time.Hour))
	var id uuid.UUID
	w.must(w.pool.QueryRow(context.Background(), `
		INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur,
		                      pickup_point, dropoff_point, status, created_at)
		VALUES ($1, $2, $3, $4, 1, 2.50,
		        ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326),
		        ST_SetSRID(ST_MakePoint(26.17, 40.90), 4326), $5, $6)
		RETURNING id`, occurrence, request, w.passenger, askID, status, created).Scan(&id))
	return id
}

func (w *statusWorld) read(request uuid.UUID) store.RequestStatus {
	w.t.Helper()
	got, err := store.ReadRequestStatus(context.Background(), w.pool, request, w.passenger, statusNow)
	if err != nil {
		w.t.Fatalf("ReadRequestStatus: %v", err)
	}
	return got
}

func (w *statusWorld) tomorrow() time.Time { return statusNow.Add(14 * time.Hour) }

// Two requests for the same journey, each agreed with its own departure. The
// answer for each is the booking that carries its request_id, not whichever
// booking looks like it.
func TestRequestStatusUsesExactBooking(t *testing.T) {
	w := newStatusWorld(t)
	first := w.request("matched", statusNow.Add(-5*time.Hour), statusNow.Add(-3*time.Hour))
	second := w.openRequest("matched")
	firstOcc := w.occurrence("completed", statusNow.Add(-4*time.Hour))
	secondOcc := w.occurrence("scheduled", w.tomorrow())
	firstBooking := w.booking(first, firstOcc, "completed", statusNow.Add(-48*time.Hour))
	secondBooking := w.booking(second, secondOcc, "confirmed", statusNow.Add(-time.Hour))

	a := w.read(first)
	if a.Status != "completed" || a.BookingID == nil || *a.BookingID != firstBooking ||
		a.OccurrenceID == nil || *a.OccurrenceID != firstOcc {
		t.Fatalf("first request = %+v, want completed on booking %s / %s", a, firstBooking, firstOcc)
	}
	b := w.read(second)
	if b.Status != "matched" || b.BookingID == nil || *b.BookingID != secondBooking ||
		b.OccurrenceID == nil || *b.OccurrenceID != secondOcc {
		t.Fatalf("second request = %+v, want matched on booking %s / %s", b, secondBooking, secondOcc)
	}
	if b.AskExpiresAt != nil {
		t.Fatalf("a matched request carries an ask expiry: %v", b.AskExpiresAt)
	}
}

// The six states, one request each, with the fields the contract ties to them.
func TestRequestStatusSixStates(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	done := w.occurrence("completed", statusNow.Add(-4*time.Hour))
	expiry := statusNow.Add(25 * time.Minute)

	open := w.openRequest("open")
	asking := w.openRequest("asking")
	w.ask(asking, occ, "pending", "matcher", expiry)
	matched := w.openRequest("matched")
	w.booking(matched, occ, "confirmed", statusNow.Add(-time.Hour))
	cancelled := w.openRequest("cancelled")
	expired := w.openRequest("expired")
	completed := w.request("matched", statusNow.Add(-5*time.Hour), statusNow.Add(-3*time.Hour))
	w.booking(completed, done, "completed", statusNow.Add(-48*time.Hour))

	for _, c := range []struct {
		name    string
		request uuid.UUID
		want    string
		ask     bool
		booking bool
	}{
		{"open", open, "open", false, false},
		{"asking", asking, "asking", true, false},
		{"matched", matched, "matched", false, true},
		{"cancelled", cancelled, "cancelled", false, false},
		{"expired", expired, "expired", false, false},
		{"completed", completed, "completed", false, true},
	} {
		got := w.read(c.request)
		if got.Status != c.want {
			t.Errorf("%s: status %q, want %q", c.name, got.Status, c.want)
		}
		if (got.AskExpiresAt != nil) != c.ask {
			t.Errorf("%s: ask_expires_at %v, want present=%v", c.name, got.AskExpiresAt, c.ask)
		}
		if (got.BookingID != nil) != c.booking || (got.OccurrenceID != nil) != c.booking {
			t.Errorf("%s: booking %v / occurrence %v, want present=%v", c.name, got.BookingID, got.OccurrenceID, c.booking)
		}
		if c.ask && !got.AskExpiresAt.Equal(expiry) {
			t.Errorf("%s: ask_expires_at %v, want %v", c.name, got.AskExpiresAt, expiry)
		}
	}
}

// The driver cancelled. The request row can still say matched for a while: the
// job that reopens it has not run. The passenger is told their booking was
// cancelled, not that they have a seat. Once the request is reopened it is
// being searched again.
func TestRequestStatusAfterDriverCancellation(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())

	for _, booking := range []string{"cancelled_by_driver", "cancelled_by_passenger", "no_show"} {
		req := w.openRequest("matched")
		w.booking(req, w.occurrence("scheduled", w.tomorrow()), booking, statusNow.Add(-time.Hour))
		if got := w.read(req); got.Status != "cancelled" || got.BookingID != nil || got.OccurrenceID != nil {
			t.Errorf("request matched, booking %s: %+v, want cancelled with no booking", booking, got)
		}
	}

	reopened := w.openRequest("open")
	w.booking(reopened, occ, "cancelled_by_driver", statusNow.Add(-time.Hour))
	if got := w.read(reopened); got.Status != "open" || got.BookingID != nil {
		t.Errorf("reopened request = %+v, want open", got)
	}

	// Reopened and the window has gone by in the meantime: nothing to wait for.
	late := w.request("open", statusNow.Add(-3*time.Hour), statusNow.Add(-time.Minute))
	if got := w.read(late); got.Status != "expired" {
		t.Errorf("reopened request past its window = %+v, want expired", got)
	}
}

// A second driver took over after the first cancelled. A late notification
// about the first booking still lands on today's truth, because the live
// booking comes before any older cancellation.
func TestRequestStatusAfterRematch(t *testing.T) {
	w := newStatusWorld(t)
	req := w.openRequest("matched")
	oldOcc := w.occurrence("scheduled", w.tomorrow())
	newOcc := w.occurrence("scheduled", w.tomorrow().Add(time.Hour))
	w.booking(req, oldOcc, "cancelled_by_driver", statusNow.Add(-3*time.Hour))
	second := w.booking(req, newOcc, "confirmed", statusNow.Add(-time.Hour))

	got := w.read(req)
	if got.Status != "matched" || got.BookingID == nil || *got.BookingID != second ||
		got.OccurrenceID == nil || *got.OccurrenceID != newOcc {
		t.Fatalf("after a rematch = %+v, want matched on the second booking %s / %s", got, second, newOcc)
	}
}

// An ask whose deadline has passed is not "asking", whatever its row says. The
// sweeper has not run yet; the window decides between searching and giving up.
func TestRequestStatusWithExpiredPendingAsk(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())

	stale := w.openRequest("asking")
	w.ask(stale, occ, "pending", "matcher", statusNow.Add(-time.Minute))
	if got := w.read(stale); got.Status != "open" || got.AskExpiresAt != nil {
		t.Errorf("lapsed ask, window open = %+v, want open", got)
	}

	closed := w.request("asking", statusNow.Add(-3*time.Hour), statusNow.Add(-time.Minute))
	w.ask(closed, occ, "pending", "matcher", statusNow.Add(-2*time.Minute))
	if got := w.read(closed); got.Status != "expired" || got.AskExpiresAt != nil {
		t.Errorf("lapsed ask, window closed = %+v, want expired", got)
	}

	// A driver's own offer is a different flow, and an ask on a departure that
	// was cancelled is nobody's question any more.
	offered := w.openRequest("open")
	w.ask(offered, occ, "pending", "driver", statusNow.Add(time.Hour))
	if got := w.read(offered); got.Status != "open" || got.AskExpiresAt != nil {
		t.Errorf("driver offer = %+v, want open", got)
	}
	gone := w.openRequest("asking")
	w.ask(gone, w.occurrence("cancelled", w.tomorrow()), "pending", "matcher", statusNow.Add(time.Hour))
	if got := w.read(gone); got.Status != "open" || got.AskExpiresAt != nil {
		t.Errorf("ask on a cancelled departure = %+v, want open", got)
	}
}

// An ask whose driver has been blocked or suspended cannot be answered. The
// passenger is still searching, not waiting on somebody who will never reply.
func TestRequestStatusIgnoresAnAskFromADriverWhoCannotAnswer(t *testing.T) {
	w := newStatusWorld(t)
	occ := w.occurrence("scheduled", w.tomorrow())
	expiry := statusNow.Add(time.Hour)

	blocked := w.openRequest("asking")
	w.ask(blocked, occ, "pending", "matcher", expiry)
	w.must(w.exec(`INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1, $2)`, w.driver, w.passenger))
	if got := w.read(blocked); got.Status != "open" || got.AskExpiresAt != nil || got.DriverName != nil {
		t.Errorf("ask from a blocked driver = %+v, want open with no driver", got)
	}

	suspended := w.openRequest("asking")
	w.ask(suspended, occ, "pending", "matcher", expiry)
	w.must(w.exec(`UPDATE users SET status = 'suspended' WHERE id = $1`, w.driver))
	if got := w.read(suspended); got.Status != "open" || got.AskExpiresAt != nil || got.DriverName != nil {
		t.Errorf("ask from a suspended driver = %+v, want open with no driver", got)
	}
}

// Somebody else's request and one that never existed are the same answer.
func TestRequestStatusNotFoundForAnotherPassenger(t *testing.T) {
	w := newStatusWorld(t)
	req := w.openRequest("open")

	for name, args := range map[string][2]uuid.UUID{
		"another passenger": {req, w.driver},
		"no such request":   {uuid.New(), w.passenger},
	} {
		_, err := store.ReadRequestStatus(context.Background(), w.pool, args[0], args[1], statusNow)
		if !errors.Is(err, store.ErrRequestNotFound) {
			t.Errorf("%s: err = %v, want ErrRequestNotFound", name, err)
		}
	}
}

// Rows that cannot both be true are an error, not a guess.
func TestRequestStatusInconsistentData(t *testing.T) {
	w := newStatusWorld(t)

	// Matched, and nothing says with whom.
	orphan := w.openRequest("matched")
	// A confirmed seat on a departure that was cancelled.
	dead := w.openRequest("matched")
	w.booking(dead, w.occurrence("cancelled", w.tomorrow()), "confirmed", statusNow.Add(-time.Hour))

	for name, id := range map[string]uuid.UUID{"matched without booking": orphan, "confirmed on cancelled trip": dead} {
		_, err := store.ReadRequestStatus(context.Background(), w.pool, id, w.passenger, statusNow)
		if !errors.Is(err, store.ErrRequestInconsistent) {
			t.Errorf("%s: err = %v, want ErrRequestInconsistent", name, err)
		}
	}
}
