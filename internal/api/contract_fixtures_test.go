package api_test

// The main answers of the API, kept as JSON in fixtures/contract. This test
// says the server still produces those shapes; app_flutter/test/data/
// contract_test.dart says the app parses them and that the fake backends it
// tests against send nothing else. After a deliberate change:
//
//	UPDATE_CONTRACT=1 go test ./internal/api -run Contract

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"carpool/internal/guest"
)

const contractDir = "../../fixtures/contract"

// shapeDiff says where got and want are not the same shape: the same keys, and
// values of the same kind. A null fits anything, and a list is judged by all
// its elements together.
func shapeDiff(path string, want, got []any) []string {
	want, got = withoutNulls(want), withoutNulls(got)
	if len(want) == 0 || len(got) == 0 {
		return nil
	}
	if a, b := kind(want[0]), kind(got[0]); a != b {
		return []string{fmt.Sprintf("%s: was %s, is %s", path, a, b)}
	}
	var out []string
	switch want[0].(type) {
	case map[string]any:
		w, g := merged(want), merged(got)
		for k := range w {
			if _, ok := g[k]; !ok {
				out = append(out, path+"."+k+": no longer sent")
				continue
			}
			out = append(out, shapeDiff(path+"."+k, w[k], g[k])...)
		}
		for k := range g {
			if _, ok := w[k]; !ok {
				out = append(out, path+"."+k+": new")
			}
		}
	case []any:
		out = shapeDiff(path+"[]", flatten(want), flatten(got))
	}
	slices.Sort(out)
	return out
}

func kind(v any) string {
	switch v.(type) {
	case map[string]any:
		return "an object"
	case []any:
		return "a list"
	case string:
		return "a string"
	case float64:
		return "a number"
	case bool:
		return "a bool"
	}
	return "null"
}

func withoutNulls(in []any) []any {
	return slices.DeleteFunc(slices.Clone(in), func(v any) bool { return v == nil })
}

func merged(objects []any) map[string][]any {
	out := map[string][]any{}
	for _, o := range objects {
		m, _ := o.(map[string]any)
		for k, v := range m {
			out[k] = append(out[k], v)
		}
	}
	return out
}

func flatten(lists []any) []any {
	var out []any
	for _, l := range lists {
		s, _ := l.([]any)
		out = append(out, s...)
	}
	return out
}

// contract reads path as token and holds the answer to fixtures/contract/name.
func (h *harness) contract(name, method, path string, body any, token string) {
	h.t.Helper()
	rec := h.do(method, path, body, token)
	if rec.Code/100 != 2 {
		h.t.Fatalf("%s: %s %s: %d %s", name, method, path, rec.Code, rec.Body.String())
	}
	var got any
	h.decode(rec, &got)
	file := filepath.Join(contractDir, name+".json")
	if os.Getenv("UPDATE_CONTRACT") != "" {
		text, err := json.MarshalIndent(got, "", "  ")
		if err != nil {
			h.t.Fatal(err)
		}
		if err := os.WriteFile(file, append(text, '\n'), 0o644); err != nil {
			h.t.Fatal(err)
		}
		return
	}
	text, err := os.ReadFile(file)
	if err != nil {
		h.t.Fatalf("%s: %v (UPDATE_CONTRACT=1 writes it)", name, err)
	}
	var want any
	if err := json.Unmarshal(text, &want); err != nil {
		h.t.Fatalf("%s: %v", name, err)
	}
	for _, d := range shapeDiff(name, []any{want}, []any{got}) {
		h.t.Error(d)
	}
}

func TestContractOfARideFromAskToHistory(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	passenger, driver, requestID, askID := h.askedAboutACar(t)
	var trip string
	h.mustQuery(`SELECT occurrence_id::text FROM asks`, &trip)

	h.contract("me", http.MethodGet, "/v1/me", nil, passenger)
	h.contract("privacy", http.MethodGet, "/v1/me/privacy", nil, passenger)
	h.contract("places", http.MethodGet, "/v1/places?q=%CE%A6%CE%AD%CF%81", nil, "")
	another, _ := h.signUp("+306900000052", "Άλλος Επιβάτης")
	h.contract("options", http.MethodPost, "/v1/options", optionsBody(nil), another)
	h.contract("my_requests", http.MethodGet, "/v1/requests/mine", nil, passenger)
	h.contract("pending_asks", http.MethodGet, "/v1/asks/pending", nil, driver)
	h.contract("ask", http.MethodGet, "/v1/asks/"+askID, nil, driver)
	h.contract("home_driver", http.MethodGet, "/v1/home", nil, driver)
	h.contract("home_waiting", http.MethodGet, "/v1/home", nil, passenger)
	h.do(http.MethodPost, "/v1/asks/"+askID+"/proposal", station, driver)
	h.contract("request_asking", http.MethodGet, "/v1/requests/"+requestID, nil, passenger)
	h.contract("accept_ask", http.MethodPost, "/v1/asks/"+askID+"/accept", nil, driver)
	h.contract("request_matched", http.MethodGet, "/v1/requests/"+requestID, nil, passenger)
	h.contract("home_passenger", http.MethodGet, "/v1/home", nil, passenger)
	h.contract("upcoming_trips", http.MethodGet, "/v1/trips/upcoming", nil, passenger)
	h.contract("send_message", http.MethodPost, "/v1/trips/"+trip+"/messages", map[string]any{"body": "Καλημέρα"}, passenger)
	h.contract("messages", http.MethodGet, "/v1/trips/"+trip+"/messages", nil, driver)
	h.contract("trip_driver", http.MethodGet, "/v1/trips/"+trip, nil, driver)
	h.contract("trip_passenger", http.MethodGet, "/v1/trips/"+trip, nil, passenger)
	// The seeded road has no schedule of its own, and the list needs one.
	h.mustExec(`INSERT INTO route_schedules (template_id, kind, oneoff_date, depart_earliest, depart_latest)
		SELECT id, 'oneoff', '2026-07-31', '08:00', '08:30' FROM route_templates`)
	h.contract("my_routes", http.MethodGet, "/v1/me/routes", nil, driver)
	h.contract("vehicles", http.MethodGet, "/v1/me/vehicles", nil, driver)

	// Close to the departure, when a phone may be called.
	h.clock.Set(time.Date(2026, 7, 30, 4, 45, 0, 0, time.UTC))
	driver, _ = h.signUp("+306900000041", "Δεύτερος Οδηγός")
	passenger, _ = h.signUp("+306900000050", "Επιβάτης")
	h.contract("trip_day_driver", http.MethodGet, "/v1/trips/"+trip, nil, driver)
	h.contract("trip_day_passenger", http.MethodGet, "/v1/trips/"+trip, nil, passenger)

	// The next day: both say it happened, and rate.
	h.clock.Advance(26 * time.Hour)
	driver, _ = h.signUp("+306900000041", "Δεύτερος Οδηγός")
	passenger, _ = h.signUp("+306900000050", "Επιβάτης")
	for _, token := range []string{driver, passenger} {
		if rec := h.do(http.MethodPost, "/v1/trips/"+trip+"/confirm", nil, token); rec.Code != http.StatusNoContent {
			t.Fatalf("confirm: %d %s", rec.Code, rec.Body.String())
		}
	}
	h.contract("past_trips", http.MethodGet, "/v1/trips/past", nil, passenger)
	h.contract("trip_completed", http.MethodGet, "/v1/trips/"+trip, nil, passenger)
}

func TestContractOfAGuestWaiting(t *testing.T) {
	w := newGuestWorld(t)
	token := w.browser("10.0.0.1").mustAsk(form("ride", w.ride.String()))
	w.contract("guest_requests", http.MethodGet, "/v1/guest/requests", nil, w.driver)
	id := w.pending(w.driver).Requests[0].ID
	w.do(http.MethodPost, "/v1/guest/requests/"+id+"/reveal", nil, w.driver)
	code := guest.Code(token)
	if rec := w.do(http.MethodPost, "/v1/guest/requests/"+id+"/accept", map[string]any{"code": code}, w.driver); rec.Code != http.StatusNoContent {
		t.Fatalf("accept the guest: %d %s", rec.Code, rec.Body.String())
	}
	w.contract("trip_guests", http.MethodGet, "/v1/trips/"+w.ride.String()+"/guests", nil, w.driver)
}
