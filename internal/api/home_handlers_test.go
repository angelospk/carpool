package api_test

import (
	"context"
	"encoding/json"
	"net/http"
	"reflect"
	"strings"
	"testing"
	"time"

	"carpool/internal/asks"
	"carpool/internal/geo"
)

// GET /v1/home is the contract of plan §3.5, field for field. The four bodies
// below are its four examples, with the ids and instants of the test world.

// home reads the home screen as a user, as loosely typed JSON.
func (h *harness) home(token string) (map[string]any, *http.Response) {
	h.t.Helper()
	rec := h.do(http.MethodGet, "/v1/home", nil, token)
	if rec.Code != http.StatusOK {
		h.t.Fatalf("GET /v1/home = %d: %s", rec.Code, rec.Body.String())
	}
	var body map[string]any
	h.decode(rec, &body)
	return body, rec.Result()
}

// sameJSON compares a body with the contract's example. Numbers and nulls are
// compared as JSON does, so 2.5 is 2.5 however it was built.
func sameJSON(t *testing.T, got map[string]any, want map[string]any) {
	t.Helper()
	raw, err := json.Marshal(want)
	if err != nil {
		t.Fatal(err)
	}
	var expected map[string]any
	if err := json.Unmarshal(raw, &expected); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, expected) {
		g, _ := json.MarshalIndent(got, "", "  ")
		e, _ := json.MarshalIndent(expected, "", "  ")
		t.Fatalf("body =\n%s\nwant\n%s", g, e)
	}
}

func (h *harness) askID(requestID string) string {
	h.t.Helper()
	var id string
	h.mustQuery(`SELECT id::text FROM asks WHERE request_id = $1::uuid`, &id, requestID)
	return id
}

func TestHomePassengerWithABooking(t *testing.T) {
	h := newHarness(t)
	_, passenger, occ := h.bookedTrip(t)
	loc := testLocation()
	at := func(s string) string {
		v, err := time.Parse(time.RFC3339, s)
		if err != nil {
			t.Fatal(err)
		}
		return v.In(loc).Format(time.RFC3339)
	}
	var passengerID, requestID, bookingID string
	h.mustQuery(`SELECT id::text FROM users WHERE phone = '+306900000032'`, &passengerID)
	h.mustQuery(`SELECT id::text FROM ride_requests`, &requestID)
	h.mustQuery(`SELECT id::text FROM bookings`, &bookingID)

	got, res := h.home(passenger)
	if cc := res.Header.Get("Cache-Control"); cc != "private, no-store" {
		t.Errorf("Cache-Control = %q, want private, no-store", cc)
	}

	// A tenth of the way along a twenty-minute road.
	pickup := got["next_trip"].(map[string]any)["pickup_at"].(string)
	parsed, err := time.Parse(time.RFC3339, pickup)
	if err != nil || parsed.Sub(time.Date(2026, 7, 30, 4, 32, 0, 0, time.UTC)).Abs() > time.Second {
		t.Errorf("pickup_at = %q, want 07:32 Athens time", pickup)
	}
	got["next_trip"].(map[string]any)["pickup_at"] = "<checked>"

	sameJSON(t, got, map[string]any{
		"server_time": h.clock.Now().In(loc).Format(time.RFC3339),
		"user":        map[string]any{"id": passengerID, "name": "Επιβάτης"},
		"next_trip": map[string]any{
			"id":                occ.String(),
			"role":              "passenger",
			"status":            "matched",
			"request_id":        requestID,
			"booking_id":        bookingID,
			"depart_earliest":   at("2026-07-30T04:30:00Z"),
			"depart_latest":     at("2026-07-30T05:00:00Z"),
			"pickup_at":         "<checked>",
			"pickup_label":      "A",
			"destination_label": "B",
			"driver_name":       "Οδηγός",
			"car_model":         "Yaris",
			"car_color":         nil,
			"seats":             1,
			"seats_free":        2,
			"passenger_count":   1,
			"price_eur":         2.5,
			"confirmed_by_me":   false,
		},
		"pending_actions": []any{},
		"open_request":    nil,
		"recent_routes":   []any{},
	})
}

func TestHomeDriverWithAPendingAsk(t *testing.T) {
	h := newHarness(t)
	occ := h.occurrenceOf("+306900000601", "Μαρία")
	driver, _ := h.signUp("+306900000601", "Μαρία")
	h.signUp("+306900000602", "Γιώργος")
	request := h.openRequest(h.userID("+306900000602"), "asking")
	h.ask(request, occ, "pending", 25*time.Minute)
	loc := testLocation()
	now := h.clock.Now()
	stamp := func(d time.Duration) string { return now.Add(d).In(loc).Format(time.RFC3339) }

	got, _ := h.home(driver)
	sameJSON(t, got, map[string]any{
		"server_time": stamp(0),
		"user":        map[string]any{"id": h.userID("+306900000601"), "name": "Μαρία"},
		"next_trip": map[string]any{
			"id":         occ,
			"role":       "driver",
			"status":     "asking",
			"request_id": nil,
			"booking_id": nil,
			// occurrenceOf types its departure as a date: midnight UTC.
			"depart_earliest":   time.Date(2026, 7, 30, 0, 0, 0, 0, time.UTC).In(loc).Format(time.RFC3339),
			"depart_latest":     stamp(24*time.Hour + 30*time.Minute),
			"pickup_at":         nil,
			"pickup_label":      "Αλεξανδρούπολη",
			"destination_label": "Φέρες",
			"driver_name":       nil,
			"car_model":         nil,
			"car_color":         nil,
			"seats":             3,
			"seats_free":        3,
			"passenger_count":   0,
			"price_eur":         nil,
			"confirmed_by_me":   false,
		},
		"pending_actions": []any{map[string]any{
			"type":           "answer_ask",
			"ask_id":         h.askID(request),
			"occurrence_id":  occ,
			"passenger_name": "Γιώργος",
			"seats":          1,
			"expires_at":     stamp(25 * time.Minute),
		}},
		"open_request":  nil,
		"recent_routes": []any{},
	})
}

func TestHomePassengerWaiting(t *testing.T) {
	h := newHarness(t)
	occ := h.occurrenceOf("+306900000611", "Μαρία")
	passenger, _ := h.signUp("+306900000612", "Γιώργος")
	request := h.openRequest(h.userID("+306900000612"), "asking")
	h.ask(request, occ, "pending", 25*time.Minute)
	loc := testLocation()
	now := h.clock.Now()
	stamp := func(d time.Duration) string { return now.Add(d).In(loc).Format(time.RFC3339) }

	got, _ := h.home(passenger)
	sameJSON(t, got, map[string]any{
		"server_time":     stamp(0),
		"user":            map[string]any{"id": h.userID("+306900000612"), "name": "Γιώργος"},
		"next_trip":       nil,
		"pending_actions": []any{},
		"open_request": map[string]any{
			"id":                request,
			"status":            "asking",
			"origin_label":      "Αλεξανδρούπολη",
			"destination_label": "Φέρες",
			"origin_lon":        25.8743,
			"origin_lat":        40.8476,
			"destination_lon":   26.1717,
			"destination_lat":   40.8975,
			"window_start":      stamp(time.Hour),
			"window_end":        stamp(3 * time.Hour),
			"seats":             1,
			"ask_expires_at":    stamp(25 * time.Minute),
			"driver_name":       "Μαρία",
			"depart_earliest":   time.Date(2026, 7, 30, 0, 0, 0, 0, time.UTC).In(loc).Format(time.RFC3339),
			"booking_id":        nil,
			"occurrence_id":     nil,
		},
		"recent_routes": []any{},
	})
}

func TestHomeWithNothingActive(t *testing.T) {
	h := newHarness(t)
	passenger, _ := h.signUp("+306900000621", "Γιώργος")

	got, _ := h.home(passenger)
	sameJSON(t, got, map[string]any{
		"server_time":     h.clock.Now().In(testLocation()).Format(time.RFC3339),
		"user":            map[string]any{"id": h.userID("+306900000621"), "name": "Γιώργος"},
		"next_trip":       nil,
		"pending_actions": []any{},
		"open_request":    nil,
		"recent_routes":   []any{},
	})

	if rec := h.do(http.MethodGet, "/v1/home", nil, ""); rec.Code != http.StatusUnauthorized {
		t.Errorf("no token: GET /v1/home = %d, want 401", rec.Code)
	}
}

// One part that cannot be read is an error for the whole screen. A 200 with
// nothing in it tells somebody with a ride in the morning that they have none,
// and the app can keep what it showed last for an error but not for a success.
func TestHomeFailureNeverReturnsEmptySuccess(t *testing.T) {
	// Each table is one of the home's parts: the trips, the asks waiting on a
	// driver, the request being waited on.
	for _, table := range []string{"trip_occurrences", "asks", "bookings", "ride_requests", "route_templates"} {
		t.Run(table, func(t *testing.T) {
			h := newHarness(t)
			passenger, _ := h.signUp("+306900000631", "Γιώργος")
			h.mustExec(`ALTER TABLE ` + table + ` RENAME TO ` + table + `_gone`)

			rec := h.do(http.MethodGet, "/v1/home", nil, passenger)
			if rec.Code != http.StatusInternalServerError || h.errorCode(rec) != "internal" {
				t.Fatalf("GET /v1/home with %s unreadable = %d %s, want 500 internal", table, rec.Code, rec.Body.String())
			}
			for _, key := range []string{"next_trip", "pending_actions", "open_request", "server_time"} {
				if strings.Contains(rec.Body.String(), key) {
					t.Errorf("the error body carries %q: %s", key, rec.Body.String())
				}
			}
		})
	}
}

// The home never asks the router. With OSRM unreachable, every call it makes
// would fail the test.
type explodingRouter struct{ t *testing.T }

func (r explodingRouter) Route(context.Context, []geo.Point) (geo.Route, error) {
	r.t.Error("the home asked the router")
	return geo.Route{}, context.DeadlineExceeded
}

func TestHomeWorksWithOSRMUnreachable(t *testing.T) {
	h := newHarnessOpts(t, false, func(s *asks.Service) *asks.Service { return s.WithRouter(explodingRouter{t}) })
	_, passenger, occ := h.bookedTrip(t)

	got, _ := h.home(passenger)
	if trip, _ := got["next_trip"].(map[string]any); trip == nil || trip["id"] != occ.String() {
		t.Fatalf("home = %+v, want the booked trip", got)
	}
}

// What the home gives each person is theirs. A third person with nothing to do
// with the trip sees none of it, and the people on the trip are not given what
// the other passengers wait at, pay, or are called.
func TestHomeShowsOnlyTheCallersData(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	other := h.secondPassenger(t)
	stranger, _ := h.signUp("+306900000641", "Άγνωστος")

	got, _ := h.home(stranger)
	sameJSON(t, got, map[string]any{
		"server_time":     h.clock.Now().In(testLocation()).Format(time.RFC3339),
		"user":            map[string]any{"id": h.userID("+306900000641"), "name": "Άγνωστος"},
		"next_trip":       nil,
		"pending_actions": []any{},
		"open_request":    nil,
		"recent_routes":   []any{},
	})

	// Other people's stops, coordinates, prices, phones, the plate: none of it
	// is in the home of anybody.
	secrets := []string{
		"Μέστη πλατεία", "Κομοτηνή σταθμός", // the second passenger's stops
		"25.9", "25.95", "25.82", "25.98", "40.85", // coordinates
		"+3069000000", // any phone
		"ABC-1234",    // the plate
		"1.8",         // the second passenger's price
		"Δεύτερη",     // her name, to the other passenger
	}
	for name, token := range map[string]string{"passenger": passenger, "driver": driver} {
		rec := h.do(http.MethodGet, "/v1/home", nil, token)
		for _, s := range secrets {
			if name == "driver" && s == "Δεύτερη" {
				continue // the driver knows who is aboard
			}
			if strings.Contains(rec.Body.String(), s) {
				t.Errorf("%s's home contains %q: %s", name, s, rec.Body.String())
			}
		}
	}

	// The second passenger's home is their own seat.
	var second map[string]any
	h.decode(h.do(http.MethodGet, "/v1/home", nil, other), &second)
	trip, _ := second["next_trip"].(map[string]any)
	if trip == nil || trip["id"] != occ.String() || trip["seats"] != float64(2) || trip["price_eur"] != 1.8 ||
		trip["pickup_label"] != "Μέστη πλατεία" || trip["passenger_count"] != float64(2) {
		t.Errorf("second passenger's trip = %+v", trip)
	}
}

// The home and the trip screen give the same pickup time to the passenger, and
// the driver's first stop is the same instant.
func TestHomePickupMatchesTripStops(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	h.secondPassenger(t)

	stopsAt := func(token string, mine bool) (first string) {
		var trip struct {
			Stops []struct {
				Kind string  `json:"kind"`
				Mine bool    `json:"mine"`
				At   *string `json:"at"`
			} `json:"stops"`
		}
		h.decode(h.do(http.MethodGet, "/v1/trips/"+occ.String(), nil, token), &trip)
		for _, s := range trip.Stops {
			if s.Kind == "pickup" && (!mine || s.Mine) && s.At != nil {
				return *s.At
			}
		}
		t.Fatalf("no pickup stop in %+v", trip.Stops)
		return ""
	}
	pickup := func(token string) string {
		got, _ := h.home(token)
		return got["next_trip"].(map[string]any)["pickup_at"].(string)
	}

	sameInstant := func(a, b string) bool {
		ta, errA := time.Parse(time.RFC3339, a)
		tb, errB := time.Parse(time.RFC3339, b)
		if errA != nil || errB != nil {
			t.Fatalf("not RFC 3339: %q (%v), %q (%v)", a, errA, b, errB)
		}
		return ta.Equal(tb)
	}
	if home, trip := pickup(passenger), stopsAt(passenger, true); !sameInstant(home, trip) {
		t.Errorf("passenger: home pickup_at %s, trip stop %s", home, trip)
	}
	if home, trip := pickup(driver), stopsAt(driver, false); !sameInstant(home, trip) {
		t.Errorf("driver: home pickup_at %s, first trip stop %s", home, trip)
	}
}
