package api_test

import (
	"context"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"

	"carpool/internal/places"
)

type boardWords struct {
	Say    string `json:"say"`
	Answer string `json:"answer"`
}

type dayPassenger struct {
	ID          uuid.UUID   `json:"id"`
	BookingID   string      `json:"booking_id"`
	Board       *boardWords `json:"board"`
	ToPointM    *int        `json:"to_point_m"`
	ComeToYou   *bool       `json:"come_to_you"`
	TrustMarked *bool       `json:"trust_marked"`
}

type dayTrip struct {
	Board          *boardWords `json:"board"`
	PlateConfirmed *bool       `json:"plate_confirmed"`
	ComeToYou      *struct {
		WalkM   int `json:"walk_m"`
		WalkMin int `json:"walk_min"`
	} `json:"come_to_you"`
	TrustMarked *bool          `json:"trust_marked"`
	Passengers  []dayPassenger `json:"passengers"`
}

func (h *harness) dayView(t *testing.T, occ uuid.UUID, token string) dayTrip {
	t.Helper()
	rec := h.do(http.MethodGet, "/v1/trips/"+occ.String(), nil, token)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET trip: %d %s", rec.Code, rec.Body.String())
	}
	var out dayTrip
	h.decode(rec, &out)
	return out
}

func (h *harness) bookingOf(t *testing.T, phone string) string {
	t.Helper()
	var id uuid.UUID
	h.mustQuery(`SELECT b.id FROM bookings b JOIN users u ON u.id = b.passenger_id WHERE u.phone = $1`, &id, phone)
	return id.String()
}

func (h *harness) status(t *testing.T, want int, code, method, path string, body any, token string) {
	t.Helper()
	rec := h.do(method, path, body, token)
	if rec.Code != want {
		t.Fatalf("%s %s: %d, want %d; %s", method, path, rec.Code, want, rec.Body.String())
	}
	if code != "" && h.errorCode(rec) != code {
		t.Fatalf("%s %s: code %s, want %s", method, path, h.errorCode(rec), code)
	}
}

func (h *harness) count1(t *testing.T, sql string, args ...any) int {
	t.Helper()
	var n int
	if err := h.pool.QueryRow(context.Background(), sql, args...).Scan(&n); err != nil {
		t.Fatalf("count: %v", err)
	}
	return n
}

func (h *harness) share(t *testing.T, occ uuid.UUID, token string, lat, lon float64) {
	t.Helper()
	h.status(t, http.StatusNoContent, "", http.MethodPut, "/v1/trips/"+occ.String()+"/position",
		map[string]any{"lat": lat, "lon": lon}, token)
}

func together(n int, f func()) {
	var wg sync.WaitGroup
	for range n {
		wg.Add(1)
		go func() {
			defer wg.Done()
			f()
		}()
	}
	wg.Wait()
}

func TestBoardWordsAreTheSameForTheTwoAndNobodyElse(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	second := h.addSecondPassenger(t, occ)

	mine := h.dayView(t, occ, passenger)
	if mine.Board == nil || mine.Board.Say == "" || mine.Board.Answer == "" {
		t.Fatalf("passenger board = %+v", mine.Board)
	}
	if mine.PlateConfirmed == nil || *mine.PlateConfirmed || mine.ComeToYou != nil || mine.TrustMarked == nil || *mine.TrustMarked {
		t.Errorf("passenger extras = %+v", mine)
	}
	if again := h.dayView(t, occ, passenger); *again.Board != *mine.Board {
		t.Errorf("words changed: %v then %v", mine.Board, again.Board)
	}
	for _, p := range mine.Passengers {
		if p.Board != nil || p.ToPointM != nil || p.ComeToYou != nil || p.TrustMarked != nil {
			t.Errorf("a passenger was told about a seat: %+v", p)
		}
	}

	booking := h.bookingOf(t, "+306900000032")
	found := false
	for _, p := range h.dayView(t, occ, driver).Passengers {
		if p.BookingID == booking {
			found = true
			if p.Board == nil || *p.Board != *mine.Board || p.ComeToYou == nil || *p.ComeToYou || p.ToPointM != nil {
				t.Errorf("driver sees %+v, passenger has %+v", p, mine.Board)
			}
		}
	}
	if !found {
		t.Fatal("the driver does not see the booking")
	}
	if other := h.dayView(t, occ, second); other.Board == nil {
		t.Error("the second passenger has no words")
	}
}

func TestPlateConfirm(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	stranger, _ := h.signUp("+306900000099", "Ξένος")
	booking := h.bookingOf(t, "+306900000032")
	path := "/v1/bookings/" + booking + "/plate-confirm"
	yes := map[string]any{"matches": true}

	h.status(t, http.StatusNotFound, "not_found", http.MethodPost, path, yes, driver)
	h.status(t, http.StatusNotFound, "not_found", http.MethodPost, path, yes, stranger)
	h.status(t, http.StatusConflict, "not_now", http.MethodPost, path, yes, passenger)
	h.leavesIn(10 * time.Minute)
	h.status(t, http.StatusBadRequest, "invalid_request", http.MethodPost, path, map[string]any{}, passenger)
	together(4, func() { h.do(http.MethodPost, path, yes, passenger) })
	h.status(t, http.StatusNoContent, "", http.MethodPost, path, map[string]any{"matches": false}, passenger)
	if n := h.count1(t, `SELECT count(*) FROM plate_confirmations WHERE matches`); n != 1 {
		t.Fatalf("rows = %d, want the first answer only", n)
	}
	if v := h.dayView(t, occ, passenger); !*v.PlateConfirmed {
		t.Error("plate_confirmed is false after confirming")
	}
	car := h.vehicles(driver)[0]
	if car["plate_confirmations"] != float64(1) || car["badge"] != false {
		t.Fatalf("car = %v", car)
	}

	h.mustExec(`UPDATE vehicles SET plate = 'ΚΜΝ-9999'`)
	car = h.vehicles(driver)[0]
	if car["plate_confirmations"] != float64(0) || car["badge"] != false {
		t.Fatalf("a new plate kept the count: %v", car)
	}
	if v := h.dayView(t, occ, passenger); *v.PlateConfirmed {
		t.Error("a new plate is still confirmed")
	}
}

// bookAnother puts one more rider on the trip, seat and all.
func (h *harness) bookAnother(t *testing.T, occ uuid.UUID, phone string) (token, booking string) {
	t.Helper()
	token, _ = h.signUp(phone, "Τρίτος")
	var passengerID, requestID, askID, id uuid.UUID
	h.mustQuery(`SELECT id FROM users WHERE phone = $1`, &passengerID, phone)
	h.mustQuery(`INSERT INTO ride_requests (passenger_id, origin, destination, window_start, window_end, kind, status)
		VALUES ($1, ST_SetSRID(ST_MakePoint(25.84,40.85),4326), ST_SetSRID(ST_MakePoint(25.96,40.85),4326),
		'2026-07-30T04:00:00Z','2026-07-30T06:00:00Z','open','matched') RETURNING id`, &requestID, passengerID)
	h.mustQuery(`INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km, pickup_point, dropoff_point,
		suggested_price_eur, itinerary_version, status, expires_at)
		SELECT id, $2, 5, 2, origin, destination, 2.50, 0, 'accepted', now()+interval '1 hour'
		  FROM ride_requests WHERE id = $1 RETURNING id`, &askID, requestID, occ)
	h.mustQuery(`INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur, pickup_point, dropoff_point)
		SELECT $2, id, passenger_id, $3, 1, 2.50, origin, destination FROM ride_requests WHERE id = $1 RETURNING id`,
		&id, requestID, occ, askID)
	return token, id.String()
}

func TestPlateBadgeNeedsThreeDifferentPassengers(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	second := h.addSecondPassenger(t, occ)
	third, thirdBooking := h.bookAnother(t, occ, "+306900000034")
	h.leavesIn(10 * time.Minute)
	yes := map[string]any{"matches": true}
	confirm := func(booking, token string) {
		h.status(t, http.StatusNoContent, "", http.MethodPost, "/v1/bookings/"+booking+"/plate-confirm", yes, token)
	}
	confirm(h.bookingOf(t, "+306900000032"), passenger)
	confirm(h.bookingOf(t, "+306900000033"), second)
	if car := h.vehicles(driver)[0]; car["plate_confirmations"] != float64(2) || car["badge"] != false {
		t.Fatalf("two: %v", car)
	}
	confirm(thirdBooking, third)
	if car := h.vehicles(driver)[0]; car["plate_confirmations"] != float64(3) || car["badge"] != true {
		t.Fatalf("three: %v", car)
	}
}

func TestVehicleKeepsItsAC(t *testing.T) {
	h := newHarness(t)
	driver, _ := h.signUp("+306900000031", "Οδηγός")
	body := map[string]any{"make": "Toyota", "model": "Yaris", "fuel": "petrol", "plate": "ΑΒΓ-1234", "engine_cc": 998, "ac": true}
	h.status(t, http.StatusCreated, "", http.MethodPost, "/v1/me/vehicles", body, driver)
	delete(body, "ac")
	h.status(t, http.StatusCreated, "", http.MethodPost, "/v1/me/vehicles", body, driver)
	cars := h.vehicles(driver)
	if cars[0]["ac"] != true || cars[1]["ac"] != nil || cars[1]["badge"] != false || cars[1]["plate_confirmations"] != float64(0) {
		t.Fatalf("cars = %v", cars)
	}
}

// nearAPoint moves the booking's pickup to a real meeting point.
func (h *harness) nearAPoint() places.MeetingPoint {
	p := places.AllPoints()[0]
	h.mustExec(`UPDATE bookings SET pickup_point = ST_SetSRID(ST_MakePoint($1,$2),4326)`, p.Lon, p.Lat)
	return p
}

func TestStopRequest(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	stranger, _ := h.signUp("+306900000099", "Ξένος")
	p := places.AllPoints()[0]
	path := "/v1/bookings/" + h.bookingOf(t, "+306900000032") + "/stop-request"

	h.status(t, http.StatusNotFound, "not_found", http.MethodPost, path, nil, driver)
	h.status(t, http.StatusNotFound, "not_found", http.MethodPost, path, nil, stranger)
	h.status(t, http.StatusConflict, "not_now", http.MethodPost, path, nil, passenger)
	h.leavesIn(10 * time.Minute)
	h.share(t, occ, driver, p.Lat, p.Lon)

	answers := make(chan string, 5)
	together(5, func() { answers <- h.do(http.MethodPost, path, nil, passenger).Body.String() })
	first := <-answers
	if !strings.Contains(first, `"label"`) {
		t.Fatalf("no stop: %s", first)
	}
	for range 4 {
		if got := <-answers; got != first {
			t.Errorf("answers differ: %s vs %s", got, first)
		}
	}
	if n := h.count1(t, `SELECT count(*) FROM outbox WHERE payload->>'event' = 'stop_requested'`); n != 1 {
		t.Fatalf("driver notices = %d, want 1", n)
	}
}

func TestStopRequestWithoutAPositionHasNoStop(t *testing.T) {
	h := newHarness(t)
	_, passenger, _ := h.bookedTrip(t)
	h.leavesIn(10 * time.Minute)
	rec := h.do(http.MethodPost, "/v1/bookings/"+h.bookingOf(t, "+306900000032")+"/stop-request", nil, passenger)
	if rec.Code != http.StatusOK || strings.TrimSpace(rec.Body.String()) != `{"stop":null}` {
		t.Fatalf("%d %s", rec.Code, rec.Body.String())
	}
}

func TestComeToYou(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	stranger, _ := h.signUp("+306900000099", "Ξένος")
	path := "/v1/bookings/" + h.bookingOf(t, "+306900000032") + "/come-to-you"

	h.status(t, http.StatusNotFound, "not_found", http.MethodPost, path, nil, passenger)
	h.status(t, http.StatusNotFound, "not_found", http.MethodPost, path, nil, stranger)
	h.status(t, http.StatusNotFound, "not_found", http.MethodDelete, path, nil, passenger)
	h.status(t, http.StatusConflict, "position_not_shared", http.MethodPost, path, nil, driver)
	h.leavesIn(10 * time.Minute)
	// 0.004 degrees of longitude at 40.85 N is about 336 m.
	h.share(t, occ, passenger, 40.85, 25.824)
	h.mustExec(`UPDATE trip_live_positions SET updated_at = updated_at - interval '6 minutes', observed_at = observed_at - interval '6 minutes'`)
	h.status(t, http.StatusConflict, "position_not_shared", http.MethodPost, path, nil, driver)
	if p := h.dayView(t, occ, driver).Passengers[0]; p.ToPointM != nil {
		t.Errorf("a stale position gave %d m", *p.ToPointM)
	}
	h.mustExec(`DELETE FROM trip_live_positions`)
	h.share(t, occ, passenger, 40.85, 25.824)

	together(4, func() { h.status(t, http.StatusOK, "", http.MethodPost, path, nil, driver) })
	mine := h.dayView(t, occ, passenger)
	if mine.ComeToYou == nil || mine.ComeToYou.WalkM < 320 || mine.ComeToYou.WalkM > 350 || mine.ComeToYou.WalkMin != 5 {
		t.Fatalf("come_to_you = %+v", mine.ComeToYou)
	}
	seat := h.dayView(t, occ, driver).Passengers[0]
	if !*seat.ComeToYou || seat.ToPointM == nil || *seat.ToPointM != mine.ComeToYou.WalkM {
		t.Errorf("driver sees %+v", seat)
	}
	if n := h.count1(t, `SELECT count(*) FROM outbox WHERE payload->>'event' = 'driver_coming'`); n != 1 {
		t.Fatalf("notices = %d, want 1", n)
	}
	h.status(t, http.StatusNoContent, "", http.MethodDelete, path, nil, driver)
	h.status(t, http.StatusNoContent, "", http.MethodDelete, path, nil, driver)
	if h.dayView(t, occ, passenger).ComeToYou != nil {
		t.Error("still coming after cancel")
	}
	if n := h.count1(t, `SELECT count(*) FROM outbox WHERE payload->>'event' = 'driver_not_coming'`); n != 1 {
		t.Fatalf("cancel notices = %d, want 1", n)
	}
}

type trustBody struct {
	Checks    int  `json:"checks"`
	Needed    int  `json:"needed"`
	Verified  bool `json:"verified"`
	CheckedBy []struct {
		Name string    `json:"name"`
		At   time.Time `json:"at"`
	} `json:"checked_by"`
	RatingsCount int `json:"ratings_count"`
	RidesKept    int `json:"rides_kept"`
	RidesTotal   int `json:"rides_total"`
}

func TestTrustMark(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	stranger, _ := h.signUp("+306900000099", "Ξένος")
	path := "/v1/bookings/" + h.bookingOf(t, "+306900000032") + "/trust-mark"
	yes := map[string]any{"same": true}
	trust := func(token string) trustBody {
		rec := h.do(http.MethodGet, "/v1/me/trust", nil, token)
		var out trustBody
		h.decode(rec, &out)
		return out
	}

	if got := trust(passenger); got.Checks != 0 || got.Needed != 3 || got.Verified || got.CheckedBy == nil || got.RidesTotal != 0 {
		t.Fatalf("empty = %+v", got)
	}
	h.status(t, http.StatusNotFound, "not_found", http.MethodPost, path, yes, stranger)
	h.status(t, http.StatusConflict, "not_now", http.MethodPost, path, yes, driver)
	h.leavesIn(-26 * time.Hour)
	h.status(t, http.StatusConflict, "not_now", http.MethodPost, path, yes, driver)
	h.leavesIn(30 * time.Minute)
	h.status(t, http.StatusNoContent, "", http.MethodPost, path, map[string]any{"same": false}, driver)
	if n := h.count1(t, `SELECT count(*) FROM trust_marks`); n != 0 {
		t.Fatalf("same:false wrote %d", n)
	}
	together(4, func() { h.do(http.MethodPost, path, yes, driver) })
	if n := h.count1(t, `SELECT count(*) FROM trust_marks`); n != 1 {
		t.Fatalf("marks = %d, want 1", n)
	}
	got := trust(passenger)
	if got.Checks != 1 || len(got.CheckedBy) != 1 || got.CheckedBy[0].Name != "Οδηγός" {
		t.Fatalf("trust = %+v", got)
	}
	if !*h.dayView(t, occ, driver).Passengers[0].TrustMarked || *h.dayView(t, occ, passenger).TrustMarked {
		t.Error("trust_marked is per caller")
	}
	h.status(t, http.StatusNoContent, "", http.MethodPost, path, yes, passenger)
	if !*h.dayView(t, occ, passenger).TrustMarked || trust(driver).Checks != 1 {
		t.Error("the passenger's mark of the driver is missing")
	}

	h.mustExec(`UPDATE bookings SET status = 'completed'`)
	if got := trust(passenger); got.RidesKept != 1 || got.RidesTotal != 1 {
		t.Errorf("rides = %+v", got)
	}
	if got := trust(driver); got.RidesKept != 1 || got.RidesTotal != 1 {
		t.Errorf("driver rides = %+v", got)
	}
}
