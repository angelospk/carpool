package api_test

import (
	"math"
	"net/http"
	"testing"
	"time"
)

func TestHomeRecentRoutesAndPastTripsConfirmedByMe(t *testing.T) {
	h := newHarness(t)
	_, _, occ := h.bookedTrip(t)
	var bookingID string
	h.mustQuery(`SELECT id::text FROM bookings`, &bookingID)

	// Move clock past the trip so it appears in past trips and recent_routes,
	// and mint a fresh token at the new clock instant.
	h.clock.Set(time.Date(2026, 7, 30, 8, 0, 0, 0, time.UTC))
	passenger, _ := h.signUp("+306900000032", "Επιβάτης")

	// Before passenger confirms: confirmed_by_me is false.
	var past struct {
		Trips []struct {
			BookingID     string `json:"booking_id"`
			ConfirmedByMe bool   `json:"confirmed_by_me"`
		} `json:"trips"`
	}
	rec := h.do(http.MethodGet, "/v1/trips/past", nil, passenger)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /v1/trips/past = %d: %s", rec.Code, rec.Body.String())
	}
	h.decode(rec, &past)
	if len(past.Trips) != 1 || past.Trips[0].BookingID != bookingID || past.Trips[0].ConfirmedByMe {
		t.Fatalf("past trips before confirm = %+v, want 1 unconfirmed trip", past.Trips)
	}

	// Confirm from the passenger side: confirmed_by_me becomes true.
	if rec := h.do(http.MethodPost, "/v1/trips/"+occ.String()+"/confirm", nil, passenger); rec.Code != http.StatusNoContent {
		t.Fatalf("POST confirm = %d: %s", rec.Code, rec.Body.String())
	}
	past.Trips = nil
	h.decode(h.do(http.MethodGet, "/v1/trips/past", nil, passenger), &past)
	if len(past.Trips) != 1 || !past.Trips[0].ConfirmedByMe {
		t.Fatalf("past trips after confirm = %+v, want confirmed_by_me=true", past.Trips)
	}

	// GET /v1/home carries recent_routes with the passenger's own coordinates and labels.
	got, _ := h.home(passenger)
	recent, ok := got["recent_routes"].([]any)
	if !ok || len(recent) != 1 {
		t.Fatalf("recent_routes = %#v, want 1 item", got["recent_routes"])
	}
	first := recent[0].(map[string]any)
	if first["booking_id"] != bookingID || first["driver_name"] != "Οδηγός" {
		t.Errorf("recent route = %+v, want booking %s driver Οδηγός", first, bookingID)
	}
	if math.Abs(first["origin_lon"].(float64)-25.82) > 0.001 || math.Abs(first["origin_lat"].(float64)-40.85) > 0.001 {
		t.Errorf("recent route origin = (%v, %v), want (25.82, 40.85)", first["origin_lon"], first["origin_lat"])
	}
}

func TestRequestStatusCarriesDriverAndCoordinates(t *testing.T) {
	h := newHarness(t)
	occ := h.occurrenceOf("+306900000701", "Νίκος")
	passenger, _ := h.signUp("+306900000702", "Άννα")
	reqID := h.openRequest(h.userID("+306900000702"), "asking")
	h.ask(reqID, occ, "pending", 15*time.Minute)

	rec := h.do(http.MethodGet, "/v1/requests/"+reqID, nil, passenger)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /v1/requests/%s = %d: %s", reqID, rec.Code, rec.Body.String())
	}
	var got struct {
		Status         string  `json:"status"`
		OriginLon      float64 `json:"origin_lon"`
		OriginLat      float64 `json:"origin_lat"`
		DestLon        float64 `json:"destination_lon"`
		DestLat        float64 `json:"destination_lat"`
		DriverName     *string `json:"driver_name"`
		DepartEarliest *string `json:"depart_earliest"`
	}
	h.decode(rec, &got)
	if got.Status != "asking" {
		t.Fatalf("status = %q, want asking", got.Status)
	}
	if got.DriverName == nil || *got.DriverName != "Νίκος" {
		t.Errorf("driver_name = %v, want Νίκος", got.DriverName)
	}
	if got.DepartEarliest == nil || *got.DepartEarliest == "" {
		t.Errorf("depart_earliest = %v, want non-empty timestamp", got.DepartEarliest)
	}
	if math.Abs(got.OriginLon-25.8743) > 0.001 || math.Abs(got.OriginLat-40.8476) > 0.001 ||
		math.Abs(got.DestLon-26.1717) > 0.001 || math.Abs(got.DestLat-40.8975) > 0.001 {
		t.Errorf("coords = (%v,%v)->(%v,%v), want (25.8743,40.8476)->(26.1717,40.8975)",
			got.OriginLon, got.OriginLat, got.DestLon, got.DestLat)
	}
}

func TestAskCarriesPickupPointAndTime(t *testing.T) {
	h := newHarness(t)
	occ := h.occurrenceOf("+306900000711", "Οδηγός")
	driver, _ := h.signUp("+306900000711", "Οδηγός")
	h.signUp("+306900000712", "Ελένη")
	reqID := h.openRequest(h.userID("+306900000712"), "asking")
	h.ask(reqID, occ, "pending", 10*time.Minute)
	askID := h.askID(reqID)

	rec := h.do(http.MethodGet, "/v1/asks/"+askID, nil, driver)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /v1/asks/%s = %d: %s", askID, rec.Code, rec.Body.String())
	}
	var got struct {
		PickupLon float64 `json:"pickup_lon"`
		PickupLat float64 `json:"pickup_lat"`
		PickupAt  string  `json:"pickup_at"`
	}
	h.decode(rec, &got)
	if math.Abs(got.PickupLon-25.8743) > 0.001 || math.Abs(got.PickupLat-40.8476) > 0.001 {
		t.Errorf("pickup = (%v, %v), want (25.8743, 40.8476)", got.PickupLon, got.PickupLat)
	}
	if _, err := time.Parse(time.RFC3339, got.PickupAt); err != nil {
		t.Errorf("pickup_at = %q: %v", got.PickupAt, err)
	}
}
