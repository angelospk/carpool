package api_test

import (
	"net/http"
	"testing"
	"time"
)

// A passenger who travels in a closed circle is in nobody's public count.
func TestPopularPlacesLeaveOutAPrivatePassenger(t *testing.T) {
	h := newHarness(t)
	_, passenger, occ := h.bookedTrip(t)
	h.otherDriversTo(occ, 2)
	h.addSecondPassenger(t, occ)
	h.mustExec(`UPDATE bookings SET status = 'completed' WHERE occurrence_id = $1`, occ)
	h.mustExec(`UPDATE trip_occurrences SET depart_earliest = $2,
	            depart_latest = $2 WHERE id = $1`, occ, h.clock.Now().Add(-48*time.Hour))
	h.mustExec(`UPDATE ride_requests SET visibility = '{"layer": 1}' WHERE id IN
	            (SELECT request_id FROM bookings WHERE occurrence_id = $1 LIMIT 1)`, occ)

	got := h.popular(passenger, "lat=40.85&lon=25.80")
	if len(got) != 1 || got[0].Rides != nil {
		t.Fatalf("places = %+v, want a sign with no count: one of the three is private", got)
	}
}

// Taking an answer back takes back what it said about who may ride.
func TestAClearedTravelAnswerHidesNobody(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000050", "Οδηγός")
	put := func(prefs []map[string]any) {
		t.Helper()
		rec := h.do(http.MethodPut, "/v1/me/travel-prefs", map[string]any{"prefs": prefs}, token)
		if rec.Code/100 != 2 {
			t.Fatalf("travel prefs: %d %s", rec.Code, rec.Body.String())
		}
	}
	put([]map[string]any{{"topic": "pets", "value": 0, "must": false}, {"topic": "talk", "value": 0, "must": false}})
	put([]map[string]any{})

	var left int
	h.mustQuery(`SELECT count(*) FROM user_preferences`, &left)
	if left != 0 {
		t.Fatalf("%d tags outlived their answers", left)
	}
}

// The deadline is for where the car really gets to, its stops included.
func TestLatestArrivalCountsTheStops(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")

	shown := h.options(t, passenger, optionsBody(nil)).Options[0].ArriveAt
	at := func(arrive time.Time) map[string]any {
		return optionsBody(map[string]any{"latest_arrival": arrive.UTC().Format(time.RFC3339)})
	}
	if out := h.options(t, passenger, at(shown.Add(time.Minute))); len(out.Options) != 1 {
		t.Fatalf("by the time shown: options = %+v, want the car", out.Options)
	}
	early := at(shown.Add(-time.Minute))
	if out := h.options(t, passenger, early); len(out.Options) != 0 {
		t.Fatalf("a minute earlier: options = %+v, want none", out.Options)
	}
	if rec := h.do(http.MethodPost, "/v1/requests", early, passenger); rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	var asked int
	h.mustQuery(`SELECT count(*) FROM asks`, &asked)
	if asked != 0 {
		t.Errorf("a car that arrives too late was asked")
	}
}

// «Καλύτερα» does not hide a car, it puts it lower.
func TestAPreferredAnswerPutsTheOtherCarLower(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	_, _, early := h.bookedTrip(t)
	late := h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	h.mustExec(`INSERT INTO travel_prefs (user_id, topic, value, must)
	            SELECT id, 'smoking', CASE phone WHEN '+306900000031' THEN 2 ELSE 0 END, false
	              FROM users WHERE phone IN ('+306900000031', '+306900000041', '+306900000050')`)

	got := h.options(t, passenger, optionsBody(nil)).Options
	if len(got) != 2 || got[0].OccurrenceID != late.String() || got[1].OccurrenceID != early.String() {
		t.Fatalf("options = %+v, want the non-smoker first though it arrives later", got)
	}
	if rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger); rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	var asked string
	h.mustQuery(`SELECT occurrence_id::text FROM asks WHERE status = 'pending'`, &asked)
	if asked != late.String() {
		t.Errorf("asked %s first, want the non-smoker %s", asked, late)
	}
}
