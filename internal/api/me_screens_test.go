package api_test

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"carpool/internal/api"
	"carpool/internal/radar"
)

// must issues a request and fails unless it answers with status.
func (h *harness) must(t *testing.T, status int, method, path string, body any, token string) string {
	t.Helper()
	rec := h.do(method, path, body, token)
	if rec.Code != status {
		t.Fatalf("%s %s: %d %s", method, path, rec.Code, rec.Body.String())
	}
	return rec.Body.String()
}

type watchList struct {
	Watches []struct {
		ID   string `json:"id"`
		Hits []struct {
			OccurrenceID uuid.UUID `json:"occurrence_id"`
			SeatsFree    int       `json:"seats_free"`
		} `json:"hits"`
	} `json:"watches"`
}

func (h *harness) watches(t *testing.T, token string) watchList {
	t.Helper()
	var out watchList
	h.decode(h.do(http.MethodGet, "/v1/me/watches", nil, token), &out)
	return out
}

func watchBody(extra map[string]any) map[string]any {
	body := map[string]any{
		"origin":      map[string]any{"lat": 40.85, "lon": 25.85, "label": "Λουτρός"},
		"destination": map[string]any{"lat": 40.85, "lon": 25.95, "label": "Φέρες"},
	}
	for k, v := range extra {
		body[k] = v
	}
	return body
}

// A watch finds what a search would, and nothing the admission rule hides.
func TestARadarWatchFindsOnlyWhatMayBeSeen(t *testing.T) {
	h := newHarness(t)
	occurrence := h.anotherDriverOnTheRoad(t) // Thursday 08:00 in Athens
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	h.must(t, 201, "POST", "/v1/me/watches", watchBody(map[string]any{"days": []int{4}}), passenger)
	h.must(t, 201, "POST", "/v1/me/watches", watchBody(map[string]any{"days": []int{5}}), passenger)
	h.must(t, 201, "POST", "/v1/me/watches", watchBody(map[string]any{"after_min": 9 * 60}), passenger)
	h.must(t, 201, "POST", "/v1/me/watches", watchBody(map[string]any{"destination": nil, "max_road_min": 90}), passenger)
	got := h.watches(t, passenger)
	counts := []int{}
	for _, w := range got.Watches {
		counts = append(counts, len(w.Hits))
	}
	if len(counts) != 4 || counts[0] != 1 || counts[1] != 0 || counts[2] != 0 || counts[3] != 1 {
		t.Fatalf("hits per watch: %v", counts)
	}
	if got.Watches[0].Hits[0].OccurrenceID != occurrence || got.Watches[0].Hits[0].SeatsFree != 3 {
		t.Fatalf("hit: %+v", got.Watches[0].Hits[0])
	}

	// The same push once, however often the departure is woken.
	for range 2 {
		if err := radar.Notify(context.Background(), h.pool, occurrence, h.clock.Now()); err != nil {
			t.Fatal(err)
		}
	}
	var pushes int
	h.mustQuery(`SELECT count(*) FROM outbox WHERE idempotency_key LIKE 'watch_hit:%'`, &pushes)
	if pushes != 2 {
		t.Fatalf("pushes = %d, want one for each of the two watches that match", pushes)
	}

	// A driver who shows their car to favourites only is not found.
	h.mustExec(`INSERT INTO user_privacy (user_id, seen_layer) SELECT id, 1 FROM users WHERE phone = '+306900000041'`)
	if len(h.watches(t, passenger).Watches[0].Hits) != 0 {
		t.Fatal("a hidden car was found")
	}
	h.mustExec(`DELETE FROM user_privacy`)

	first := got.Watches[0].ID
	h.must(t, 204, "POST", "/v1/me/watches/"+first+"/dismiss", map[string]any{"occurrence_id": occurrence}, passenger)
	if len(h.watches(t, passenger).Watches[0].Hits) != 0 {
		t.Fatal("a ride turned down came back")
	}
	other, _ := h.signUp("+306900000051", "Άλλος")
	h.must(t, 404, "DELETE", "/v1/me/watches/"+first, nil, other)
	h.must(t, 204, "PATCH", "/v1/me/watches/"+first, map[string]any{"active": false}, passenger)
	h.must(t, 204, "DELETE", "/v1/me/watches/"+first, nil, passenger)
	h.must(t, 400, "POST", "/v1/me/watches", watchBody(map[string]any{"days": []int{9}}), passenger)
}

// A rule answers a new ask for the driver, through the same accept and decline.
func TestARuleAnswersANewAsk(t *testing.T) {
	for _, c := range []struct{ action, request, push string }{
		{"yes", "matched", "rule_accepted:%"},
		{"no", "open", ""},
	} {
		t.Run(c.action, func(t *testing.T) {
			h := newRoutedMatcherHarness(t)
			h.anotherDriverOnTheRoad(t)
			driver := h.signIn(t, "+306900000041")
			rule := map[string]any{"kind": "who", "action": c.action, "who": "anyone", "minutes": 60, "enabled": true}
			h.must(t, 200, "PUT", "/v1/me/rules", map[string]any{"rules": []any{rule}}, driver)
			passenger, _ := h.signUp("+306900000050", "Επιβάτης")
			rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger)
			if rec.Code >= 300 {
				t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
			}
			var request string
			h.mustQuery(`SELECT status FROM ride_requests`, &request)
			if request != c.request {
				t.Fatalf("request is %q, want %q", request, c.request)
			}
			var rules struct {
				LastWeek struct{ Yes, No int } `json:"last_week"`
			}
			h.decode(h.do(http.MethodGet, "/v1/me/rules", nil, driver), &rules)
			if rules.LastWeek.Yes+rules.LastWeek.No != 1 {
				t.Fatalf("last week: %+v", rules.LastWeek)
			}
			news := h.must(t, 200, "GET", "/v1/me/news", nil, driver)
			if !strings.Contains(news, `"auto_`+c.action+`"`) {
				t.Fatalf("news does not say what was answered: %s", news)
			}
			// The question waits for the rule, so no push can leave between the
			// ask and its automatic answer.
			var early int
			h.mustQuery(`SELECT count(*) FROM outbox WHERE payload->>'event' = 'ask_created'
				AND run_after <= '`+h.clock.Now().UTC().Format(time.RFC3339Nano)+`'`, &early)
			if early != 0 {
				t.Fatalf("the question is due at once")
			}
			if c.push != "" {
				var n int
				h.mustQuery(`SELECT count(*) FROM outbox WHERE idempotency_key LIKE '`+c.push+`'`, &n)
				if n != 1 {
					t.Fatalf("the driver is told %d times", n)
				}
			}
		})
	}
}

// "pet" is false, not null, on a request without an animal.
func TestAPetRuleLeavesAPassengerWithoutOneAlone(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	driver := h.signIn(t, "+306900000041")
	rule := map[string]any{"kind": "pets", "action": "no", "enabled": true}
	h.must(t, 200, "PUT", "/v1/me/rules", map[string]any{"rules": []any{rule}}, driver)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	if rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger); rec.Code >= 300 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	var status string
	h.mustQuery(`SELECT status FROM asks`, &status)
	if status != "pending" {
		t.Fatalf("the ask is %q, want it left for the driver", status)
	}
}

// Search hides a car at an hour the passenger is already spoken for, so radar
// must not announce it.
func TestARadarWatchSkipsAnHourAlreadySpokenFor(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	h.must(t, 201, "POST", "/v1/me/watches", watchBody(nil), passenger)
	if got := h.watches(t, passenger); len(got.Watches[0].Hits) != 1 {
		t.Fatalf("before asking: %+v", got.Watches[0].Hits)
	}
	if rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger); rec.Code >= 300 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	if got := h.watches(t, passenger); len(got.Watches[0].Hits) != 0 {
		t.Fatalf("after asking: %+v", got.Watches[0].Hits)
	}
}

func TestAnInvalidRuleIsRefused(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000050", "Νίκη")
	bad := map[string]any{"rules": []any{map[string]any{"kind": "pets", "action": "yes", "enabled": true}}}
	h.must(t, 400, "PUT", "/v1/me/rules", bad, token)
}

func TestOnlyTheMusicInCommonIsShown(t *testing.T) {
	h := newHarness(t)
	driver, passenger, _ := h.bookedTrip(t)
	h.mustExec(`UPDATE trip_occurrences SET depart_earliest = now() + interval '1 day', depart_latest = now() + interval '1 day'`)
	h.must(t, 200, "PUT", "/v1/me/music", map[string]any{"items": []string{"Ρεμπέτικα", "  ρεμπέτικα ", "Τζαζ"}}, driver)
	body := h.must(t, 200, "PUT", "/v1/me/music", map[string]any{"items": []string{"ρεμπέτικα", "Τρύπες"}}, passenger)
	if !strings.Contains(body, `"shared":[{"name":"Οδηγός","items":["Ρεμπέτικα"]}]`) || strings.Contains(body, "Τζαζ") {
		t.Fatalf("passenger sees: %s", body)
	}
	stranger, _ := h.signUp("+306900000050", "Ξένος")
	if body := h.must(t, 200, "GET", "/v1/me/music", nil, stranger); !strings.Contains(body, `"shared":[]`) {
		t.Fatalf("a stranger sees: %s", body)
	}
}

// A way of contact opens between two only when both allow it.
func TestAClosedChannelIsNotHandedOut(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occurrence := h.bookedTrip(t)
	h.mustExec(`UPDATE users SET facebook_handle = 'nikos.d', instagram_handle = 'nikos.d' WHERE phone = '+306900000031'`)
	path := "/v1/trips/" + occurrence.String()
	if body := h.must(t, 200, "GET", path, nil, passenger); !strings.Contains(body, "instagram.com") {
		t.Fatalf("by default: %s", body)
	}
	h.must(t, 204, "PUT", "/v1/me/channels", map[string]any{"off": []string{"instagram"}}, driver)
	body := h.must(t, 200, "GET", path, nil, passenger)
	if strings.Contains(body, "instagram.com") || !strings.Contains(body, "facebook.com") {
		t.Fatalf("instagram off: %s", body)
	}
	h.must(t, 204, "PUT", "/v1/me/channels", map[string]any{"hidden": true}, passenger)
	if body := h.must(t, 200, "GET", path, nil, passenger); strings.Contains(body, "facebook.com") {
		t.Fatalf("the caller closed everything and still sees: %s", body)
	}
	h.must(t, 400, "PUT", "/v1/me/channels", map[string]any{"off": []string{"pigeon"}}, passenger)
}

func TestTheSafetyContactIsKeptExportedAndErased(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000050", "Μαρία")
	h.must(t, 400, "PUT", "/v1/me/safety-contact", map[string]any{"name": "Ελένη", "phone": "abc"}, token)
	h.must(t, 204, "PUT", "/v1/me/safety-contact",
		map[string]any{"name": "Ελένη", "phone": "690 000 0001", "on_start": true}, token)
	if body := h.must(t, 200, "GET", "/v1/me/safety-contact", nil, token); !strings.Contains(body, `"phone":"6900000001"`) {
		t.Fatalf("kept: %s", body)
	}
	h.must(t, 200, "PUT", "/v1/me/music", map[string]any{"items": []string{"Τζαζ"}}, token)
	h.must(t, 201, "POST", "/v1/me/watches", watchBody(nil), token)
	export := h.must(t, 200, "GET", "/v1/me/export", nil, token)
	for _, want := range []string{"Ελένη", "Τζαζ", "Λουτρός", "answer_rules"} {
		if !strings.Contains(export, want) {
			t.Errorf("the export has no %s", want)
		}
	}
	h.must(t, 204, "DELETE", "/v1/me", map[string]any{"code": requestDeleteCode(h, token)}, token)
	var left int
	h.mustQuery(`SELECT (SELECT count(*) FROM safety_contacts) + (SELECT count(*) FROM ride_watches)
	             + (SELECT count(*) FROM users WHERE music <> '{}')`, &left)
	if left != 0 {
		t.Fatalf("%d rows survived the account", left)
	}
}

func TestSupportWritesNoNumbersWithoutConfiguration(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000050", "Μαρία")
	if body := h.must(t, 200, "GET", "/v1/support", nil, token); !strings.Contains(body, `"items":[],"total_eur":null`) {
		t.Fatalf("unconfigured: %s", body)
	}
	h = newHarnessDeps(t, false, nil, func(d *api.Deps) {
		d.Support = api.Support{Costs: []api.Cost{{Label: "Server", Cents: 1200}, {Label: "SMS", Cents: 950}}}
	})
	token, _ = h.signUp("+306900000050", "Μαρία")
	if body := h.must(t, 200, "GET", "/v1/support", nil, token); !strings.Contains(body, `"total_eur":21.5`) {
		t.Fatalf("configured: %s", body)
	}
}

func TestNewsListsWhatWaitsAndWhatLapsed(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	driver := h.signIn(t, "+306900000041")
	passenger, _ := h.signUp("+306900000050", "Μαρία Ν")
	h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger)
	if body := h.must(t, 200, "GET", "/v1/me/news", nil, driver); !strings.Contains(body, `"kind":"ask"`) ||
		!strings.Contains(body, `"name":"Μαρία"`) {
		t.Fatalf("pending: %s", body)
	}
	h.clock.Advance(time.Hour)
	driver = h.signIn(t, "+306900000041")
	if body := h.must(t, 200, "GET", "/v1/me/news", nil, driver); !strings.Contains(body, `"kind":"ask_expired"`) {
		t.Fatalf("lapsed: %s", body)
	}
}

// signIn is a second sign-in of an account that exists.
func (h *harness) signIn(t *testing.T, phone string) string {
	t.Helper()
	h.clock.Advance(2 * time.Minute)
	h.must(t, 204, "POST", "/v1/auth/otp/request", map[string]any{"phone": phone}, "")
	var out struct {
		AccessToken string `json:"access_token"`
	}
	h.decode(h.do(http.MethodPost, "/v1/auth/otp/verify",
		map[string]any{"phone": phone, "code": h.sms.LastCode()}, ""), &out)
	if out.AccessToken == "" {
		t.Fatal("no session")
	}
	return out.AccessToken
}
