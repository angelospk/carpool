package api_test

import (
	"net/http"
	"testing"
	"time"
)

type proposalJSON struct {
	ID    string  `json:"id"`
	AskID string  `json:"ask_id"`
	Label string  `json:"label"`
	WalkM int     `json:"walk_m"`
	Lon   float64 `json:"lon"`
}

// askedAboutACar puts one request on the corridor and returns the passenger,
// the driver, the request and the question put to the driver.
func (h *harness) askedAboutACar(t *testing.T) (passenger, driver, requestID, askID string) {
	t.Helper()
	h.anotherDriverOnTheRoad(t)
	passenger, _ = h.signUp("+306900000050", "Επιβάτης")
	rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger)
	if rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	h.mustQuery(`SELECT id::text FROM ride_requests`, &requestID)
	h.mustQuery(`SELECT id::text FROM asks`, &askID)
	// Signing in again with the driver's number.
	h.clock.Advance(2 * time.Minute)
	driver, _ = h.signUp("+306900000041", "Δεύτερος Οδηγός")
	return passenger, driver, requestID, askID
}

func (h *harness) proposal(t *testing.T, passenger, requestID string) *proposalJSON {
	t.Helper()
	rec := h.do(http.MethodGet, "/v1/requests/"+requestID, nil, passenger)
	var out struct {
		Proposal *proposalJSON `json:"proposal"`
	}
	h.decode(rec, &out)
	return out.Proposal
}

var station = map[string]any{"lon": 25.86, "lat": 40.851, "label": "Βενζινάδικο στην έξοδο"}

func TestADriverProposesAPointAndTheSeatClosesWhenThePassengerSaysYes(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	passenger, driver, requestID, askID := h.askedAboutACar(t)

	if rec := h.do(http.MethodPost, "/v1/asks/"+askID+"/proposal", station, driver); rec.Code != http.StatusNoContent {
		t.Fatalf("propose: %d %s", rec.Code, rec.Body.String())
	}
	var bookings int
	h.mustQuery(`SELECT count(*) FROM bookings`, &bookings)
	if bookings != 0 {
		t.Fatalf("a proposal booked a seat")
	}
	p := h.proposal(t, passenger, requestID)
	if p == nil || p.Label != "Βενζινάδικο στην έξοδο" || p.WalkM < 700 || p.WalkM > 1000 {
		t.Fatalf("proposal = %+v, want the station about 850 m away", p)
	}
	var before float64
	h.mustQuery(`SELECT suggested_price_eur::float8 FROM asks`, &before)

	rec := h.do(http.MethodPost, "/v1/requests/"+requestID+"/proposal/accept",
		map[string]any{"proposal_id": p.ID}, passenger)
	if rec.Code != http.StatusOK {
		t.Fatalf("accept: %d %s", rec.Code, rec.Body.String())
	}
	var lon, price float64
	h.mustQuery(`SELECT ST_X(pickup_point) FROM bookings`, &lon)
	h.mustQuery(`SELECT price_eur::float8 FROM bookings`, &price)
	if lon != 25.86 {
		t.Errorf("picked up at lon %v, want the agreed point", lon)
	}
	if price > before {
		t.Errorf("price %v went over the %v that was offered", price, before)
	}
	if p := h.proposal(t, passenger, requestID); p != nil {
		t.Errorf("proposal still shown after agreeing: %+v", p)
	}
}

func TestOnlyThePeopleOfTheAskTouchItsProposal(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	passenger, driver, requestID, askID := h.askedAboutACar(t)
	stranger, _ := h.signUp("+306900000051", "Άλλος")
	path := "/v1/asks/" + askID + "/proposal"

	for name, token := range map[string]string{"stranger": stranger, "passenger": passenger} {
		if rec := h.do(http.MethodPost, path, station, token); rec.Code != http.StatusNotFound {
			t.Errorf("%s proposing: %d, want 404", name, rec.Code)
		}
	}
	far := map[string]any{"lon": 26.20, "lat": 40.85, "label": "Μακριά"}
	if rec := h.do(http.MethodPost, path, far, driver); rec.Code != http.StatusBadRequest {
		t.Errorf("a point 30 km away: %d, want 400", rec.Code)
	}
	if rec := h.do(http.MethodPost, path, station, driver); rec.Code != http.StatusNoContent {
		t.Fatalf("propose: %d %s", rec.Code, rec.Body.String())
	}
	old := h.proposal(t, passenger, requestID)
	body := map[string]any{"proposal_id": old.ID}
	if rec := h.do(http.MethodPost, "/v1/requests/"+requestID+"/proposal/accept", body, stranger); rec.Code != http.StatusNotFound {
		t.Errorf("stranger accepting: %d, want 404", rec.Code)
	}

	// A second proposal replaces the first, and the first can no longer be agreed to.
	if rec := h.do(http.MethodPost, path, station, driver); rec.Code != http.StatusNoContent {
		t.Fatalf("propose again: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.do(http.MethodPost, "/v1/requests/"+requestID+"/proposal/accept", body, passenger); rec.Code != http.StatusConflict {
		t.Errorf("accepting the replaced point: %d %s, want 409", rec.Code, rec.Body.String())
	}

	if rec := h.do(http.MethodDelete, "/v1/requests/"+requestID+"/proposal", nil, passenger); rec.Code != http.StatusNoContent {
		t.Fatalf("refuse: %d %s", rec.Code, rec.Body.String())
	}
	if p := h.proposal(t, passenger, requestID); p != nil {
		t.Errorf("proposal still there: %+v", p)
	}
	var status string
	h.mustQuery(`SELECT status::text FROM asks`, &status)
	if status != "pending" {
		t.Errorf("ask is %s after refusing the point, want pending", status)
	}
}

// The agreed place is known by its name to both, not by the town the request
// named.
func TestTheAgreedMeetingPointKeepsItsName(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	passenger, driver, requestID, askID := h.askedAboutACar(t)
	if rec := h.do(http.MethodPost, "/v1/asks/"+askID+"/proposal", station, driver); rec.Code != http.StatusNoContent {
		t.Fatalf("propose: %d %s", rec.Code, rec.Body.String())
	}
	body := map[string]any{"proposal_id": h.proposal(t, passenger, requestID).ID}
	if rec := h.do(http.MethodPost, "/v1/requests/"+requestID+"/proposal/accept", body, passenger); rec.Code != http.StatusOK {
		t.Fatalf("accept: %d %s", rec.Code, rec.Body.String())
	}
	var tripID string
	h.mustQuery(`SELECT occurrence_id::text FROM bookings`, &tripID)
	for who, token := range map[string]string{"driver": driver, "passenger": passenger} {
		var trip struct {
			Stops []struct {
				Kind  string `json:"kind"`
				Label string `json:"label"`
			} `json:"stops"`
		}
		h.decode(h.do(http.MethodGet, "/v1/trips/"+tripID, nil, token), &trip)
		if len(trip.Stops) != 2 || trip.Stops[0].Kind != "pickup" || trip.Stops[0].Label != station["label"] {
			t.Errorf("%s sees stops %+v, want the pickup named %q", who, trip.Stops, station["label"])
		}
	}
}
