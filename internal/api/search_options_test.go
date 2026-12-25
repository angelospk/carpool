package api_test

import (
	"net/http"
	"strings"
	"testing"
	"time"
)

// The passenger of the options tests, on the corridor anotherDriverOnTheRoad
// publishes: 25.80 to 26.00 at 40.85, leaving 05:00Z on 30 July, 20 minutes.
func optionsBody(extra map[string]any) map[string]any {
	body := map[string]any{
		"origin_lon": 25.85, "origin_lat": 40.85, "origin_label": "Λουτρός",
		"destination_lon": 25.95, "destination_lat": 40.85, "destination_label": "Φέρες",
		"window_start": "2026-07-30T04:30:00Z", "window_end": "2026-07-30T06:00:00Z",
	}
	for k, v := range extra {
		body[k] = v
	}
	return body
}

type optionList struct {
	Options []struct {
		OccurrenceID string    `json:"occurrence_id"`
		DepartAt     time.Time `json:"depart_at"`
		ArriveAt     time.Time `json:"arrive_at"`
		MaxPriceEUR  *float64  `json:"max_price_eur"`
		Fits         bool      `json:"fits"`
		Ratings      int       `json:"rating_count"`
		Rating       *float64  `json:"rating_average"`
	} `json:"options"`
}

func (h *harness) options(t *testing.T, token string, body map[string]any) optionList {
	t.Helper()
	rec := h.do(http.MethodPost, "/v1/options", body, token)
	if rec.Code != http.StatusOK {
		t.Fatalf("options: %d %s", rec.Code, rec.Body.String())
	}
	var out optionList
	h.decode(rec, &out)
	return out
}

func TestOptionsShowsTheCarsWithoutAskingAnybody(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	occurrence := h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")

	out := h.options(t, passenger, optionsBody(nil))
	if len(out.Options) != 1 || out.Options[0].OccurrenceID != occurrence.String() {
		t.Fatalf("options = %+v, want the one car on the road", out.Options)
	}
	o := out.Options[0]
	// A quarter of the way along a 20 minute road: picked up at 05:05, dropped
	// at three quarters, 05:15.
	if want := time.Date(2026, 7, 30, 5, 5, 0, 0, time.UTC); !o.DepartAt.Equal(want) {
		t.Errorf("depart_at = %v, want %v", o.DepartAt, want)
	}
	if want := time.Date(2026, 7, 30, 5, 15, 0, 0, time.UTC); o.ArriveAt.Before(want) || o.ArriveAt.After(want.Add(2*time.Minute)) {
		t.Errorf("arrive_at = %v, want about %v", o.ArriveAt, want)
	}
	if !o.Fits {
		t.Errorf("fits = false for a passenger with no luggage")
	}
	if o.Ratings != 0 || o.Rating != nil {
		t.Errorf("rating = %v of %d, want none", o.Rating, o.Ratings)
	}
	var asked int
	h.mustQuery(`SELECT count(*) FROM asks`, &asked)
	if asked != 0 {
		t.Errorf("a preview asked %d drivers", asked)
	}
}

func TestOptionsMarksTheCarThatCannotTakeTheLuggage(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	occurrence := h.anotherDriverOnTheRoad(t)
	h.mustExec(`UPDATE trip_occurrences SET luggage = 'none', luggage_capacity = 0 WHERE id = $1`, occurrence)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")

	out := h.options(t, passenger, optionsBody(map[string]any{"luggage": "suitcase"}))
	if len(out.Options) != 1 || out.Options[0].Fits {
		t.Fatalf("options = %+v, want the car listed as not fitting", out.Options)
	}
}

func TestAPetIsNotTakenToADriverWhoSaidNoPets(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	h.mustExec(`INSERT INTO user_preferences (user_id, tag)
		SELECT id, 'no_pets' FROM users WHERE phone = '+306900000041'`)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")

	if out := h.options(t, passenger, optionsBody(map[string]any{"pet": true})); len(out.Options) != 0 {
		t.Fatalf("with a pet: options = %+v, want none", out.Options)
	}
	if out := h.options(t, passenger, optionsBody(nil)); len(out.Options) != 1 {
		t.Fatalf("without a pet: options = %+v, want the car", out.Options)
	}

	rec := h.do(http.MethodPost, "/v1/requests", optionsBody(map[string]any{"pet": true}), passenger)
	if rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	var asked int
	h.mustQuery(`SELECT count(*) FROM asks`, &asked)
	if asked != 0 {
		t.Errorf("a no-pets driver was asked %d times", asked)
	}
}

func TestLatestArrivalLeavesOutACarThatGetsThereLate(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")

	late := optionsBody(map[string]any{"latest_arrival": "2026-07-30T05:10:00Z"})
	if out := h.options(t, passenger, late); len(out.Options) != 0 {
		t.Fatalf("by 05:10: options = %+v, want none", out.Options)
	}
	ok := optionsBody(map[string]any{"latest_arrival": "2026-07-30T05:30:00Z"})
	if out := h.options(t, passenger, ok); len(out.Options) != 1 {
		t.Fatalf("by 05:30: options = %+v, want the car", out.Options)
	}
	rec := h.do(http.MethodPost, "/v1/requests", late, passenger)
	if rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	var asked int
	h.mustQuery(`SELECT count(*) FROM asks`, &asked)
	if asked != 0 {
		t.Errorf("a car that arrives too late was asked")
	}
}

func TestThePickedCarIsAskedFirst(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	_, _, booked := h.bookedTrip(t)
	other := h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	h.mustExec(`UPDATE trip_occurrences SET seats_free = seats_total WHERE id = $1`, booked)

	cars := h.options(t, passenger, optionsBody(nil)).Options
	if len(cars) < 2 {
		t.Skipf("the fixture offers %d cars on this road", len(cars))
	}
	// Whichever the matcher would not take first.
	pick := cars[len(cars)-1].OccurrenceID
	rec := h.do(http.MethodPost, "/v1/requests", optionsBody(map[string]any{"prefer_occurrence_id": pick}), passenger)
	if rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	var got string
	h.mustQuery(`SELECT occurrence_id::text FROM asks WHERE status = 'pending' AND request_id IN
		(SELECT id FROM ride_requests WHERE preferred_occurrence_id IS NOT NULL)`, &got)
	if got != pick {
		t.Errorf("asked %s, want the picked %s (other %s)", got, pick, other)
	}
}

// The car picked from the list filled before the request arrived: say so,
// and keep nothing. A retry of a request that exists is still answered with it.
func TestAPickedCarThatFilledSaysNoSeats(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	_, _, booked := h.bookedTrip(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	h.mustExec(`UPDATE trip_occurrences SET seats_free = 0 WHERE id = $1`, booked)

	body := optionsBody(map[string]any{"prefer_occurrence_id": booked})
	rec := h.do(http.MethodPost, "/v1/requests", body, passenger)
	if rec.Code != http.StatusConflict || !strings.Contains(rec.Body.String(), "no_seats") {
		t.Fatalf("request: %d %s, want 409 no_seats", rec.Code, rec.Body.String())
	}
	var kept int
	h.mustQuery(`SELECT count(*) FROM ride_requests WHERE preferred_occurrence_id IS NOT NULL`, &kept)
	if kept != 0 {
		t.Errorf("a refused request was kept")
	}

	if rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger); rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.do(http.MethodPost, "/v1/requests", body, passenger); rec.Code != http.StatusOK {
		t.Fatalf("again: %d %s, want the request that exists", rec.Code, rec.Body.String())
	}
}

func TestTheRequestSaysWhoWasAsked(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger)
	var made struct {
		ID string `json:"request_id"`
	}
	h.decode(rec, &made)

	var got struct {
		Asked []struct {
			Status   string    `json:"status"`
			DepartAt time.Time `json:"depart_at"`
		} `json:"asked"`
	}
	h.decode(h.do(http.MethodGet, "/v1/requests/"+made.ID, nil, passenger), &got)
	if len(got.Asked) != 1 || got.Asked[0].Status != "pending" || got.Asked[0].DepartAt.IsZero() {
		t.Fatalf("asked = %+v, want one pending driver with a time", got.Asked)
	}
}

func TestAPetCardIsSavedAndForgotten(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000050", "Επιβάτης")

	var got struct {
		Pet *struct {
			Species string `json:"species"`
			Size    string `json:"size"`
			Name    string `json:"name"`
			Caged   bool   `json:"caged"`
			Note    string `json:"note"`
		} `json:"pet"`
	}
	h.decode(h.do(http.MethodGet, "/v1/me/pet", nil, token), &got)
	if got.Pet != nil {
		t.Fatalf("a new person has a pet: %+v", got.Pet)
	}

	card := map[string]any{"species": "cat", "size": "small", "name": "Λούνα", "caged": true, "note": "Κοιμάται"}
	if rec := h.do(http.MethodPut, "/v1/me/pet", card, token); rec.Code != http.StatusNoContent {
		t.Fatalf("put: %d %s", rec.Code, rec.Body.String())
	}
	h.decode(h.do(http.MethodGet, "/v1/me/pet", nil, token), &got)
	if got.Pet == nil || got.Pet.Name != "Λούνα" || !got.Pet.Caged || got.Pet.Species != "cat" {
		t.Fatalf("pet = %+v", got.Pet)
	}

	for _, bad := range []map[string]any{
		{"species": "lion", "size": "small"},
		{"species": "cat", "size": "huge"},
		{"species": "cat", "size": "small", "note": "πάρε με στο 6900000000"},
	} {
		if rec := h.do(http.MethodPut, "/v1/me/pet", bad, token); rec.Code != http.StatusBadRequest {
			t.Errorf("put %v: %d, want 400", bad, rec.Code)
		}
	}
	if rec := h.do(http.MethodDelete, "/v1/me/pet", nil, token); rec.Code != http.StatusNoContent {
		t.Fatalf("delete: %d", rec.Code)
	}
	got.Pet = nil
	h.decode(h.do(http.MethodGet, "/v1/me/pet", nil, token), &got)
	if got.Pet != nil {
		t.Fatalf("pet after delete = %+v", got.Pet)
	}
}
