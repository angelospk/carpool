package api_test

import (
	"net/http"
	"testing"
)

// The app reads both of these; the fake backend sent them and the server did
// not (see contract_fixtures_test.go).
func TestMeCarriesTheRatingAndTheGarageTheEngine(t *testing.T) {
	h := newHarness(t)
	driver, passenger, _ := h.bookedTrip(t)

	var me struct {
		Rating *float64 `json:"rating"`
	}
	h.decode(h.do(http.MethodGet, "/v1/me", nil, passenger), &me)
	if me.Rating != nil {
		t.Errorf("rating = %v before anybody rated", *me.Rating)
	}
	h.mustExec(`INSERT INTO ratings (booking_id, rater_id, ratee_id, stars, created_at)
		SELECT b.id, t.driver_id, b.passenger_id, 4, now() - interval '8 days'
		  FROM bookings b JOIN trip_occurrences o ON o.id = b.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id`)
	for name, rec := range map[string]string{"GET": http.MethodGet, "PATCH": http.MethodPatch} {
		var body any
		if rec == http.MethodPatch {
			body = map[string]any{"bio": "γεια"}
		}
		me.Rating = nil
		h.decode(h.do(rec, "/v1/me", body, passenger), &me)
		if me.Rating == nil || *me.Rating != 4 {
			t.Errorf("%s /me rating = %v, want 4", name, me.Rating)
		}
	}

	h.mustExec(`UPDATE vehicles SET engine_cc = 1330`)
	var garage struct {
		Vehicles []struct {
			EngineCC *int `json:"engine_cc"`
		} `json:"vehicles"`
	}
	h.decode(h.do(http.MethodGet, "/v1/me/vehicles", nil, driver), &garage)
	if len(garage.Vehicles) != 1 || garage.Vehicles[0].EngineCC == nil || *garage.Vehicles[0].EngineCC != 1330 {
		t.Errorf("garage = %+v, want the engine of 1330", garage.Vehicles)
	}
}
