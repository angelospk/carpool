package api_test

import (
	"encoding/json"
	"net/http"
	"sort"
	"testing"
	"time"
)

// bookRequest agrees a request on a departure the way Accept leaves it: an
// accepted ask, and the booking that came from it. It returns the booking id.
func (h *harness) bookRequest(requestID, passengerID, occurrenceID, status string) string {
	h.t.Helper()
	var id string
	h.mustQuery(`
		WITH a AS (
			INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km,
			                  pickup_point, dropoff_point, suggested_price_eur,
			                  itinerary_version, status, expires_at)
			VALUES ($1::uuid, $2::uuid, 4, 3.0,
			        ST_SetSRID(ST_MakePoint(25.8743, 40.8476), 4326),
			        ST_SetSRID(ST_MakePoint(26.1717, 40.8975), 4326),
			        2.50, 1, 'accepted', $4)
			RETURNING id
		)
		INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur,
		                      pickup_point, dropoff_point, status)
		SELECT $2::uuid, $1::uuid, $3::uuid, a.id, 1, 2.50,
		       ST_SetSRID(ST_MakePoint(25.8743, 40.8476), 4326),
		       ST_SetSRID(ST_MakePoint(26.1717, 40.8975), 4326), $5
		  FROM a
		RETURNING id::text`, &id, requestID, occurrenceID, passengerID,
		h.clock.Now().Add(-time.Hour), status)
	return id
}

func (h *harness) userID(phone string) string {
	h.t.Helper()
	var id string
	h.mustQuery(`SELECT id::text FROM users WHERE phone = $1`, &id, phone)
	return id
}

// Only the passenger who made a request can read it, and somebody else's reads
// exactly like one that does not exist. /requests/mine still resolves to the
// list now that /requests/{id} sits beside it.
func TestGetRequestIsOwnerOnly(t *testing.T) {
	h := newHarness(t)
	owner, _ := h.signUp("+306900000401", "Επιβάτης")
	other, _ := h.signUp("+306900000402", "Άλλος")
	requestID := h.openRequest(h.userID("+306900000401"), "open")

	rec := h.do(http.MethodGet, "/v1/requests/"+requestID, nil, owner)
	if rec.Code != http.StatusOK {
		t.Fatalf("owner: GET = %d: %s", rec.Code, rec.Body.String())
	}
	var got struct {
		ID     string `json:"id"`
		Status string `json:"status"`
	}
	h.decode(rec, &got)
	if got.ID != requestID || got.Status != "open" {
		t.Fatalf("owner got %+v, want request %s open", got, requestID)
	}
	if cc := rec.Header().Get("Cache-Control"); cc != "private, no-store" {
		t.Errorf("Cache-Control = %q, want private, no-store", cc)
	}

	rec = h.do(http.MethodGet, "/v1/requests/"+requestID, nil, other)
	if rec.Code != http.StatusNotFound || h.errorCode(rec) != "not_found" {
		t.Fatalf("other user: GET = %d %s, want 404 not_found", rec.Code, rec.Body.String())
	}
	missing := h.do(http.MethodGet, "/v1/requests/11111111-1111-4111-8111-111111111111", nil, owner)
	if missing.Code != http.StatusNotFound || missing.Body.String() != rec.Body.String() {
		t.Fatalf("a request that does not exist answers %d %s, not what somebody else's does (%s)",
			missing.Code, missing.Body.String(), rec.Body.String())
	}

	if rec := h.do(http.MethodGet, "/v1/requests/not-a-uuid", nil, owner); rec.Code != http.StatusBadRequest || h.errorCode(rec) != "invalid_request" {
		t.Errorf("bad id: GET = %d %s, want 400 invalid_request", rec.Code, rec.Body.String())
	}
	if rec := h.do(http.MethodGet, "/v1/requests/"+requestID, nil, ""); rec.Code != http.StatusUnauthorized {
		t.Errorf("no token: GET = %d, want 401", rec.Code)
	}

	if mine := h.myRequests(owner); len(mine) != 1 || mine[0].ID != requestID {
		t.Errorf("/v1/requests/mine = %+v, want the one request", mine)
	}
}

func keysOf(m map[string]json.RawMessage) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}

// The body is the contract of plan §3.2, field for field: no more, no less,
// null where the example has null, and times that carry their zone.
func TestGetRequestJSONShape(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000403", "Επιβάτης")
	passenger := h.userID("+306900000403")
	now := h.clock.Now()
	loc := testLocation()
	stamp := func(d time.Duration) string { return now.Add(d).In(loc).Format(time.RFC3339) }

	wantKeys := []string{
		"ask_expires_at", "asked", "booking_id", "depart_earliest", "destination_label",
		"destination_lat", "destination_lon", "driver_name", "id", "occurrence_id",
		"origin_label", "origin_lat", "origin_lon", "proposal", "seats", "server_time", "status",
		"window_end", "window_start",
	}
	read := func(requestID string) map[string]json.RawMessage {
		t.Helper()
		rec := h.do(http.MethodGet, "/v1/requests/"+requestID, nil, token)
		if rec.Code != http.StatusOK {
			t.Fatalf("GET = %d: %s", rec.Code, rec.Body.String())
		}
		var body map[string]json.RawMessage
		h.decode(rec, &body)
		if got := keysOf(body); !equalStrings(got, wantKeys) {
			t.Fatalf("keys = %v, want %v", got, wantKeys)
		}
		return body
	}
	check := func(body map[string]json.RawMessage, field, want string) {
		t.Helper()
		if got := string(body[field]); got != want {
			t.Errorf("%s = %s, want %s", field, got, want)
		}
	}

	// asking
	asking := h.openRequest(passenger, "asking")
	occurrence := h.occurrenceOf("+306900000404", "Οδηγός")
	h.ask(asking, occurrence, "pending", 25*time.Minute)
	body := read(asking)
	check(body, "id", `"`+asking+`"`)
	check(body, "status", `"asking"`)
	check(body, "origin_label", `"Αλεξανδρούπολη"`)
	check(body, "destination_label", `"Φέρες"`)
	check(body, "window_start", `"`+stamp(time.Hour)+`"`)
	check(body, "window_end", `"`+stamp(3*time.Hour)+`"`)
	check(body, "seats", `1`)
	check(body, "ask_expires_at", `"`+stamp(25*time.Minute)+`"`)
	check(body, "booking_id", `null`)
	check(body, "occurrence_id", `null`)
	check(body, "server_time", `"`+stamp(0)+`"`)

	// matched, on a legacy row without labels
	matched := h.openRequest(passenger, "matched")
	h.mustExec(`UPDATE ride_requests SET origin_label = NULL, destination_label = NULL WHERE id = $1::uuid`, matched)
	booking := h.bookRequest(matched, passenger, occurrence, "confirmed")
	body = read(matched)
	check(body, "status", `"matched"`)
	check(body, "origin_label", `null`)
	check(body, "destination_label", `null`)
	check(body, "ask_expires_at", `null`)
	check(body, "booking_id", `"`+booking+`"`)
	check(body, "occurrence_id", `"`+occurrence+`"`)

	// open: all three optional fields are present and null
	open := read(h.openRequest(passenger, "open"))
	check(open, "status", `"open"`)
	check(open, "ask_expires_at", `null`)
	check(open, "booking_id", `null`)
	check(open, "occurrence_id", `null`)
}

func equalStrings(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

// A request the data cannot explain is a server fault, not a guess.
func TestGetRequestInconsistentDataIsInternal(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000405", "Επιβάτης")
	orphan := h.openRequest(h.userID("+306900000405"), "matched")

	rec := h.do(http.MethodGet, "/v1/requests/"+orphan, nil, token)
	if rec.Code != http.StatusInternalServerError || h.errorCode(rec) != "internal" {
		t.Fatalf("GET = %d %s, want 500 internal", rec.Code, rec.Body.String())
	}
}
