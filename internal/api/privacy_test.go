package api_test

import (
	"net/http"
	"testing"
)

const theDriver = `(SELECT id FROM users WHERE phone = '+306900000041')`

type wider struct {
	Options []struct{} `json:"options"`
	Wider   *struct {
		Layer        int  `json:"layer"`
		VerifiedOnly bool `json:"verified_only"`
	} `json:"wider"`
}

func (h *harness) search(t *testing.T, token string, extra map[string]any) wider {
	t.Helper()
	rec := h.do(http.MethodPost, "/v1/options", optionsBody(extra), token)
	if rec.Code != http.StatusOK {
		t.Fatalf("options: %d %s", rec.Code, rec.Body.String())
	}
	var out wider
	h.decode(rec, &out)
	return out
}

func (h *harness) putPrivacy(t *testing.T, token string, body map[string]any) {
	t.Helper()
	if rec := h.do(http.MethodPut, "/v1/me/privacy", body, token); rec.Code != http.StatusOK {
		t.Fatalf("privacy: %d %s", rec.Code, rec.Body.String())
	}
}

func TestPrivacyDefaultsAndAlliesAreMutual(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000060", "Νίκη")

	rec := h.do(http.MethodGet, "/v1/me/privacy", nil, token)
	var got map[string]any
	h.decode(rec, &got)
	if got["seen_layer"] != 3.0 || got["find_layer"] != 3.0 || got["verified_only"] != false || got["ally"] != false {
		t.Fatalf("defaults = %v", got)
	}
	rec = h.do(http.MethodPut, "/v1/me/privacy", map[string]any{"allies_only": true}, token)
	if rec.Code != 400 || h.errorCode(rec) != "allies_only_needs_ally" {
		t.Fatalf("allies only without being one: %d %s", rec.Code, rec.Body.String())
	}
	h.putPrivacy(t, token, map[string]any{"ally": true, "allies_only": true})
	rec = h.do(http.MethodPut, "/v1/me/privacy", map[string]any{"ally": false}, token)
	got = map[string]any{}
	h.decode(rec, &got)
	if got["allies_only"] != false {
		t.Fatalf("allies only survived turning ally off: %v", got)
	}
}

// Each way of keeping to one's own hides the same car, from either side, and
// the search says only that one more layer would find something.
func TestTheCircleHidesACarBothWays(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	cars := func(extra map[string]any) int { return len(h.search(t, passenger, extra).Options) }

	if n := cars(nil); n != 1 {
		t.Fatalf("open: %d cars", n)
	}
	// The passenger keeps to favourites.
	h.putPrivacy(t, passenger, map[string]any{"find_layer": 1})
	out := h.search(t, passenger, nil)
	if len(out.Options) != 0 || out.Wider != nil {
		// Layer 2 is the groups, and there are none: opening to it finds
		// nothing, so nothing is offered.
		t.Fatalf("favourites only: %+v", out)
	}
	h.putPrivacy(t, passenger, map[string]any{"find_layer": 2})
	out = h.search(t, passenger, nil)
	if len(out.Options) != 0 || out.Wider == nil || out.Wider.Layer != 3 {
		t.Fatalf("groups only: %+v, want an offer to open to layer 3", out)
	}
	// Opening for this one search, not for the profile.
	if n := cars(map[string]any{"visibility": map[string]any{"layer": 3}}); n != 1 {
		t.Fatalf("opened for this search: %d cars", n)
	}
	if n := cars(nil); n != 0 {
		t.Fatalf("the profile opened by itself: %d cars", n)
	}

	// The driver keeps to groups; a shared one lets the passenger in.
	h.putPrivacy(t, passenger, map[string]any{"find_layer": 3})
	h.mustExec(`INSERT INTO user_privacy (user_id, seen_layer) VALUES (` + theDriver + `, 2)`)
	if n := cars(nil); n != 0 {
		t.Fatalf("a driver kept to groups was shown: %d", n)
	}
	rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger)
	if rec.Code/100 != 2 {
		t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
	}
	var asked int
	h.mustQuery(`SELECT count(*) FROM asks`, &asked)
	if asked != 0 {
		t.Fatalf("a hidden driver was asked %d times", asked)
	}
	group := h.createGroup(passenger, "Νοσοκομείο Κομοτηνής")
	h.mustExec(`INSERT INTO group_members (group_id, user_id, role, joined_at)
		VALUES ($1, `+theDriver+`, 'member', now())`, group.ID)
	if n := cars(nil); n != 1 {
		t.Fatalf("in the same group: %d cars", n)
	}
}

func TestTheFiltersHideACarUntilItPasses(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	cars := func() int { return len(h.search(t, passenger, nil).Options) }

	h.putPrivacy(t, passenger, map[string]any{"verified_only": true})
	if n := cars(); n != 0 {
		t.Fatalf("unverified driver shown: %d", n)
	}
	for _, phone := range []string{"+306900000061", "+306900000062", "+306900000063"} {
		h.signUp(phone, "Μάρτυρας")
		h.mustExec(`INSERT INTO trust_marks (user_id, by_user, expires_at)
			SELECT `+theDriver+`, id, now() + interval '1 year' FROM users WHERE phone = $1`, phone)
	}
	if n := cars(); n != 1 {
		t.Fatalf("three marks: %d cars", n)
	}

	h.putPrivacy(t, passenger, map[string]any{"verified_only": false, "ally": true, "allies_only": true})
	if n := cars(); n != 0 {
		t.Fatalf("a driver who is no ally shown: %d", n)
	}
	h.mustExec(`INSERT INTO user_privacy (user_id, ally) VALUES (` + theDriver + `, true)`)
	if n := cars(); n != 1 {
		t.Fatalf("an ally: %d cars", n)
	}

	h.mustExec(`INSERT INTO travel_prefs (user_id, topic, value, must) VALUES (` + theDriver + `, 'smoking', 2, false)`)
	rec := h.do(http.MethodPut, "/v1/me/travel-prefs", map[string]any{
		"prefs": []map[string]any{{"topic": "smoking", "value": 0, "must": true}},
	}, passenger)
	if rec.Code != 204 {
		t.Fatalf("travel prefs: %d %s", rec.Code, rec.Body.String())
	}
	if n := cars(); n != 0 {
		t.Fatalf("a smoker shown to somebody who must not: %d", n)
	}
	var tags int
	h.mustQuery(`SELECT count(*) FROM user_preferences WHERE tag = 'no_smoking'`, &tags)
	if tags != 1 {
		t.Errorf("the older vocabulary was not written: %d", tags)
	}
}

func TestAnAnnouncementReachesEachAllowedPersonOnce(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Μαρία Π.")
	rec := h.do(http.MethodPost, "/v1/requests", optionsBody(nil), passenger)
	var made struct {
		ID string `json:"request_id"`
		Or string `json:"id"`
	}
	h.decode(rec, &made)
	if made.ID == "" {
		made.ID = made.Or
	}
	colleague, _ := h.signUp("+306900000070", "Άννα")
	muter, _ := h.signUp("+306900000071", "Γιώργος")
	a := h.createGroup(passenger, "Νοσοκομείο Κομοτηνής")
	b := h.createGroup(passenger, "Δημοκρίτειο")
	h.joinGroup(colleague, *a.Code)
	h.joinGroup(colleague, *b.Code)
	h.joinGroup(muter, *a.Code)
	if rec := h.do(http.MethodPut, "/v1/groups/"+a.ID+"/mute", map[string]any{"muted": true}, muter); rec.Code != 204 {
		t.Fatalf("mute: %d %s", rec.Code, rec.Body.String())
	}

	rec = h.do(http.MethodGet, "/v1/requests/"+made.ID+"/announce", nil, passenger)
	if rec.Code != 200 {
		t.Fatalf("preview: %d %s", rec.Code, rec.Body.String())
	}
	var preview struct {
		Message string `json:"message"`
		Groups  []struct {
			Members int `json:"members"`
		} `json:"groups"`
	}
	h.decode(rec, &preview)
	if want := "Μαρία ψάχνει θέση για Φέρες αύριο στις 07:30. Μήπως πας;"; preview.Message != want {
		t.Errorf("message = %q, want %q", preview.Message, want)
	}
	if len(preview.Groups) != 2 || preview.Groups[0].Members+preview.Groups[1].Members != 3 {
		t.Errorf("groups = %+v", preview.Groups)
	}

	send := map[string]any{"group_ids": []string{a.ID, b.ID}}
	for range 2 {
		if rec := h.do(http.MethodPost, "/v1/requests/"+made.ID+"/announce", send, passenger); rec.Code != 204 {
			t.Fatalf("announce: %d %s", rec.Code, rec.Body.String())
		}
	}
	var sent int
	h.mustQuery(`SELECT count(*) FROM outbox WHERE payload->>'event' = 'announced'`, &sent)
	if sent != 1 {
		t.Fatalf("sent %d messages, want one to the colleague", sent)
	}
	var text string
	h.mustQuery(`SELECT payload->>'text' FROM outbox WHERE payload->>'event' = 'announced'`, &text)
	if text != preview.Message {
		t.Errorf("sent %q, want what was shown", text)
	}

	// Somebody else's request is nothing to tell anybody about.
	if rec := h.do(http.MethodPost, "/v1/requests/"+made.ID+"/announce", send, colleague); rec.Code != 404 {
		t.Errorf("a stranger announced: %d", rec.Code)
	}
}

func TestAFavouriteIsSomebodyYouTravelledWith(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	var driver string
	h.mustQuery(`SELECT id::text FROM users WHERE phone = '+306900000041'`, &driver)
	if rec := h.do(http.MethodPut, "/v1/me/favorites/"+driver, nil, passenger); rec.Code != 404 {
		t.Fatalf("a stranger kept: %d %s", rec.Code, rec.Body.String())
	}
}

func TestGenderCannotLeaveABookedWomenOnlyCar(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	occurrence := h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Νίκη")
	h.mustExec(`UPDATE users SET gender = 'female', women_only = true WHERE phone = '+306900000041'`)
	h.mustExec(`UPDATE users SET gender = 'female' WHERE phone = '+306900000050'`)
	h.mustExec(`WITH rr AS (
			INSERT INTO ride_requests (passenger_id, origin, destination, window_start, window_end, kind, status)
			SELECT id, ST_SetSRID(ST_MakePoint(25.85,40.85),4326), ST_SetSRID(ST_MakePoint(25.95,40.85),4326),
			       '2026-07-30T04:30:00Z', '2026-07-30T06:00:00Z', 'open', 'matched'
			  FROM users WHERE phone = '+306900000050'
			RETURNING id, passenger_id
		), ask AS (
			INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km, pickup_point, dropoff_point,
				suggested_price_eur, itinerary_version, status, expires_at)
			SELECT id, $1, 0, 0, ST_SetSRID(ST_MakePoint(25.85,40.85),4326),
				ST_SetSRID(ST_MakePoint(25.95,40.85),4326), 1, 0, 'accepted', now() + interval '1 hour' FROM rr
			RETURNING id, request_id
		)
		INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur, pickup_point, dropoff_point)
		SELECT $1, rr.id, rr.passenger_id, ask.id, 1, 1,
			ST_SetSRID(ST_MakePoint(25.85,40.85),4326), ST_SetSRID(ST_MakePoint(25.95,40.85),4326)
		  FROM rr, ask`, occurrence)

	rec := h.do(http.MethodPatch, "/v1/me", map[string]any{"gender": "male"}, passenger)
	if rec.Code != 409 || h.errorCode(rec) != "gender_conflicts_with_booking" {
		t.Fatalf("left a women-only car's rule: %d %s", rec.Code, rec.Body.String())
	}
}

func TestARouteAnnouncementStaysInsideTheDriversOwnLayer(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	driver, _ := h.signUp("+306900000041", "Νίκος")
	colleague, _ := h.signUp("+306900000070", "Άννα")
	group := h.createGroup(driver, "Νοσοκομείο Κομοτηνής")
	h.joinGroup(colleague, *group.Code)
	var route string
	h.mustQuery(`SELECT id::text FROM route_templates`, &route)
	announce := func() int {
		t.Helper()
		rec := h.do(http.MethodPost, "/v1/routes/"+route+"/announce",
			map[string]any{"group_ids": []string{group.ID}}, driver)
		if rec.Code != 204 {
			t.Fatalf("announce: %d %s", rec.Code, rec.Body.String())
		}
		var sent int
		h.mustQuery(`SELECT count(*) FROM outbox WHERE payload->>'event' = 'announced'`, &sent)
		return sent
	}
	// Favourites only: the group does not hear of a route it cannot see.
	h.putPrivacy(t, driver, map[string]any{"seen_layer": 1})
	if n := announce(); n != 0 {
		t.Fatalf("told %d people about a route kept to favourites", n)
	}
	h.putPrivacy(t, driver, map[string]any{"seen_layer": 2})
	if n := announce(); n != 1 {
		t.Fatalf("told %d, want the colleague", n)
	}
}
