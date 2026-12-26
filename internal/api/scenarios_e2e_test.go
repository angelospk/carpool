package api_test

import (
	"math"
	"net/http"
	"strings"
	"testing"
	"time"
)

// TestScenario1FullHappyPathLifecycle follows one request from signup through
// acceptance, chat, completion, history, and a repeat request.
func TestScenario1FullHappyPathLifecycle(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	occurrence := h.occurrenceOf("+306901100001", "Οδηγός")
	driver, _ := h.signUp("+306901100001", "Οδηγός")
	passenger, _ := h.signUp("+306901100002", "Επιβάτης")
	requestID := h.openRequest(h.userID("+306901100002"), "asking")
	h.ask(requestID, occurrence, "pending", 20*time.Minute)
	askID := h.askID(requestID)

	var ask struct {
		PickupLon float64 `json:"pickup_lon"`
		PickupLat float64 `json:"pickup_lat"`
		PickupAt  string  `json:"pickup_at"`
	}
	askRec := h.do(http.MethodGet, "/v1/asks/"+askID, nil, driver)
	if askRec.Code != http.StatusOK {
		t.Fatalf("ask detail: %d %s", askRec.Code, askRec.Body.String())
	}
	h.decode(askRec, &ask)
	if math.Abs(ask.PickupLon-25.8743) > .001 || math.Abs(ask.PickupLat-40.8476) > .001 {
		t.Fatalf("ask pickup = (%v,%v), want request origin", ask.PickupLon, ask.PickupLat)
	}
	if _, err := time.Parse(time.RFC3339, ask.PickupAt); err != nil {
		t.Fatalf("ask pickup_at = %q: %v", ask.PickupAt, err)
	}

	var accepted struct {
		BookingID string `json:"booking_id"`
	}
	rec := h.do(http.MethodPost, "/v1/asks/"+askID+"/accept", nil, driver)
	if rec.Code != http.StatusOK {
		t.Fatalf("accept: %d %s", rec.Code, rec.Body.String())
	}
	h.decode(rec, &accepted)
	if accepted.BookingID == "" {
		t.Fatal("accept returned no booking id")
	}

	var request struct {
		Status     string  `json:"status"`
		BookingID  *string `json:"booking_id"`
		Occurrence *string `json:"occurrence_id"`
	}
	h.decode(h.do(http.MethodGet, "/v1/requests/"+requestID, nil, passenger), &request)
	if request.Status != "matched" || request.BookingID == nil || *request.BookingID != accepted.BookingID || request.Occurrence == nil || *request.Occurrence != occurrence {
		t.Fatalf("matched request = %+v", request)
	}

	for name, token := range map[string]string{"driver": driver, "passenger": passenger} {
		t.Run(name+" home", func(t *testing.T) {
			body, _ := h.home(token)
			trip, ok := body["next_trip"].(map[string]any)
			if !ok || trip["id"] != occurrence || body["open_request"] != nil {
				t.Fatalf("home = %+v", body)
			}
			if trip["pickup_at"] == nil || trip["pickup_at"] == "" {
				t.Fatalf("home next_trip has no pickup_at: %+v", trip)
			}
		})
	}

	chatPath := "/v1/trips/" + occurrence + "/messages"
	if rec := h.do(http.MethodPost, chatPath, map[string]any{"body": "Καλημέρα"}, passenger); rec.Code != http.StatusCreated {
		t.Fatalf("passenger chat: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.do(http.MethodPost, chatPath, map[string]any{"body": "Σε περιμένω"}, driver); rec.Code != http.StatusCreated {
		t.Fatalf("driver chat: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.do(http.MethodGet, chatPath, nil, passenger); rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), "Σε περιμένω") {
		t.Fatalf("chat transcript: %d %s", rec.Code, rec.Body.String())
	}

	// Make the departure complete and mint tokens at the new fake-clock time.
	h.clock.Set(h.clock.Now().Add(26 * time.Hour))
	driver, _ = h.signUp("+306901100001", "Οδηγός")
	passenger, _ = h.signUp("+306901100002", "Επιβάτης")
	if rec := h.do(http.MethodPost, "/v1/trips/"+occurrence+"/confirm", nil, driver); rec.Code != http.StatusNoContent {
		t.Fatalf("driver confirm: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.do(http.MethodPost, "/v1/trips/"+occurrence+"/confirm", nil, passenger); rec.Code != http.StatusNoContent {
		t.Fatalf("passenger confirm: %d %s", rec.Code, rec.Body.String())
	}

	var past struct {
		Trips []struct {
			BookingID     string `json:"booking_id"`
			ConfirmedByMe bool   `json:"confirmed_by_me"`
		} `json:"trips"`
	}
	h.decode(h.do(http.MethodGet, "/v1/trips/past", nil, passenger), &past)
	if len(past.Trips) != 1 || past.Trips[0].BookingID != accepted.BookingID || !past.Trips[0].ConfirmedByMe {
		t.Fatalf("past = %+v", past.Trips)
	}
	var driverTrip struct {
		ConfirmedByMe bool `json:"confirmed_by_me"`
	}
	h.decode(h.do(http.MethodGet, "/v1/trips/"+occurrence, nil, driver), &driverTrip)
	if !driverTrip.ConfirmedByMe {
		t.Fatalf("driver trip did not flip confirmed_by_me: %+v", driverTrip)
	}
	body, _ := h.home(passenger)
	recent, ok := body["recent_routes"].([]any)
	if !ok || len(recent) != 1 || recent[0].(map[string]any)["booking_id"] != accepted.BookingID {
		t.Fatalf("recent_routes = %+v", body["recent_routes"])
	}

	// Give Again a real next running of the same route.
	next := h.clock.Now().Add(24 * time.Hour)
	h.mustExec(`
		INSERT INTO trip_occurrences (template_id, vehicle_id, service_date, depart_earliest, depart_latest,
			seats_total, seats_free, template_revision, route_geom, route_km, route_min, pricing_mode)
		SELECT template_id, vehicle_id, $2::date, $3, $4, seats_total, seats_total, template_revision,
		       route_geom, route_km, route_min, pricing_mode
		  FROM trip_occurrences WHERE id = $1::uuid`, occurrence, next, next, next.Add(30*time.Minute))
	if rec := h.do(http.MethodPost, "/v1/bookings/"+accepted.BookingID+"/again", nil, passenger); rec.Code != http.StatusOK {
		t.Fatalf("again: %d %s", rec.Code, rec.Body.String())
	}
}

// TestScenarioRequestCreationToAcceptance covers the public request endpoint
// before the existing lifecycle test takes over at the ask boundary.
func TestScenarioRequestCreationToAcceptance(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	occurrence := h.occurrenceOf("+306901100011", "Οδηγός")
	driver, _ := h.signUp("+306901100011", "Οδηγός")
	passenger, _ := h.signUp("+306901100012", "Επιβάτης")

	var created struct {
		RequestID string `json:"request_id"`
		Asking    bool   `json:"asking"`
		AskID     string `json:"ask_id"`
	}
	rec := h.do(http.MethodPost, "/v1/requests", map[string]any{
		"origin_lon":        25.8743,
		"origin_lat":        40.8476,
		"destination_lon":   26.1717,
		"destination_lat":   40.8975,
		"origin_label":      "Αλεξανδρούπολη",
		"destination_label": "Φέρες",
		"window_start":      h.clock.Now().Add(23 * time.Hour).Format(time.RFC3339),
		"window_end":        h.clock.Now().Add(26 * time.Hour).Format(time.RFC3339),
		"seats":             1,
	}, passenger)
	if rec.Code != http.StatusCreated {
		t.Fatalf("create request: %d %s", rec.Code, rec.Body.String())
	}
	h.decode(rec, &created)
	if created.RequestID == "" || !created.Asking || created.AskID == "" {
		t.Fatalf("created request = %+v, want an active ask", created)
	}

	var accepted struct {
		BookingID string `json:"booking_id"`
	}
	rec = h.do(http.MethodPost, "/v1/asks/"+created.AskID+"/accept", nil, driver)
	if rec.Code != http.StatusOK {
		t.Fatalf("accept: %d %s", rec.Code, rec.Body.String())
	}
	h.decode(rec, &accepted)
	if accepted.BookingID == "" {
		t.Fatal("accept returned no booking id")
	}

	var got struct {
		Status     string  `json:"status"`
		BookingID  *string `json:"booking_id"`
		Occurrence *string `json:"occurrence_id"`
	}
	h.decode(h.do(http.MethodGet, "/v1/requests/"+created.RequestID, nil, passenger), &got)
	if got.Status != "matched" || got.BookingID == nil || *got.BookingID != accepted.BookingID || got.Occurrence == nil || *got.Occurrence != occurrence {
		t.Fatalf("matched request = %+v", got)
	}
}

// TestScenario2DriverCancellationAndRecovery checks cancellation state,
// coordinate preservation, and that a public share token stays dead.
func TestScenario2DriverCancellationAndRecovery(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occurrence := h.bookedTrip(t)
	var booking string
	h.mustQuery(`SELECT id::text FROM bookings LIMIT 1`, &booking)
	share := h.shareTrip(t, occurrence.String(), passenger)
	if rec := h.do(http.MethodDelete, "/v1/trips/"+occurrence.String(), nil, driver); rec.Code != http.StatusNoContent {
		t.Fatalf("cancel: %d %s", rec.Code, rec.Body.String())
	}
	var got struct {
		Status    string  `json:"status"`
		OriginLon float64 `json:"origin_lon"`
		OriginLat float64 `json:"origin_lat"`
		DestLon   float64 `json:"destination_lon"`
		DestLat   float64 `json:"destination_lat"`
	}
	h.decode(h.do(http.MethodGet, "/v1/requests/"+requestIDForBooking(t, h, booking), nil, passenger), &got)
	if got.Status != "cancelled" || math.Abs(got.OriginLon-25.82) > .001 || math.Abs(got.OriginLat-40.85) > .001 || math.Abs(got.DestLon-25.98) > .001 || math.Abs(got.DestLat-40.85) > .001 {
		t.Fatalf("cancelled request = %+v", got)
	}
	if rec := h.do(http.MethodGet, "/v1/shared-trips/"+share, nil, ""); rec.Code != http.StatusNotFound {
		t.Fatalf("cancelled share link: %d", rec.Code)
	}
	if rec := h.do(http.MethodGet, "/t/"+share, nil, ""); rec.Code != http.StatusNotFound {
		t.Fatalf("cancelled trip page: %d", rec.Code)
	}
	// A fresh booking row on the same departure must still not resurrect it.
	h.mustExec(`UPDATE bookings SET status = 'confirmed' WHERE id = $1::uuid`, booking)
	if rec := h.do(http.MethodGet, "/v1/shared-trips/"+share, nil, ""); rec.Code != http.StatusNotFound {
		t.Fatalf("old share link reactivated after rebook: %d", rec.Code)
	}
	if rec := h.do(http.MethodGet, "/t/"+share, nil, ""); rec.Code != http.StatusNotFound {
		t.Fatalf("old trip page reactivated after rebook: %d", rec.Code)
	}
}

func requestIDForBooking(t *testing.T, h *harness, booking string) string {
	t.Helper()
	var request string
	h.mustQuery(`SELECT request_id::text FROM bookings WHERE id = $1::uuid`, &request, booking)
	return request
}

// TestScenario3ContentionAndSeatCapRace verifies that the second acceptance
// cannot overbook a one-seat departure.
func TestScenario3ContentionAndSeatCapRace(t *testing.T) {
	h := newHarness(t)
	occurrence := h.occurrenceOf("+306901100031", "Οδηγός")
	driver, _ := h.signUp("+306901100031", "Οδηγός")
	_, _ = h.signUp("+306901100032", "Πρώτος")
	passengerTwo, _ := h.signUp("+306901100033", "Δεύτερος")
	h.mustExec(`UPDATE trip_occurrences SET seats_total = 1, seats_free = 1 WHERE id = $1::uuid`, occurrence)
	first := h.openRequest(h.userID("+306901100032"), "asking")
	second := h.openRequest(h.userID("+306901100033"), "asking")
	h.ask(first, occurrence, "pending", time.Hour)
	h.ask(second, occurrence, "pending", time.Hour)
	firstAsk, secondAsk := h.askID(first), h.askID(second)
	if rec := h.do(http.MethodPost, "/v1/asks/"+firstAsk+"/accept", nil, driver); rec.Code != http.StatusOK {
		t.Fatalf("first accept: %d %s", rec.Code, rec.Body.String())
	}
	rec := h.do(http.MethodPost, "/v1/asks/"+secondAsk+"/accept", nil, driver)
	if rec.Code != http.StatusConflict || (h.errorCode(rec) != "no_seats" && h.errorCode(rec) != "ask_closed") {
		t.Fatalf("second accept: %d %s", rec.Code, rec.Body.String())
	}
	var bookings int
	h.mustQuery(`SELECT count(*) FROM bookings WHERE occurrence_id = $1::uuid AND status = 'confirmed'`, &bookings, occurrence)
	if bookings != 1 {
		t.Fatalf("confirmed bookings = %d, want one", bookings)
	}
	if rec := h.do(http.MethodGet, "/v1/requests/"+second, nil, passengerTwo); rec.Code != http.StatusOK {
		t.Fatalf("second passenger status: %d %s", rec.Code, rec.Body.String())
	}
}

// TestScenario4BlockPrivacyAndIsolation verifies immediate block filtering and
// the same 404 privacy boundary for every participant-only resource.
func TestScenario4BlockPrivacyAndIsolation(t *testing.T) {
	h := newHarness(t)
	occurrence := h.occurrenceOf("+306901100041", "Οδηγός")
	driver, _ := h.signUp("+306901100041", "Οδηγός")
	passenger, _ := h.signUp("+306901100042", "Επιβάτης")
	stranger, _ := h.signUp("+306901100043", "Ξένος")
	passengerID := h.userID("+306901100042")
	driverID := h.userID("+306901100041")
	requestID := h.openRequest(passengerID, "asking")
	h.ask(requestID, occurrence, "pending", time.Hour)
	askID := h.askID(requestID)
	if rec := h.do(http.MethodPost, "/v1/users/"+driverID+"/block", nil, passenger); rec.Code != http.StatusNoContent {
		t.Fatalf("block: %d %s", rec.Code, rec.Body.String())
	}
	if got := h.pendingAsks(driver); len(got) != 0 {
		t.Fatalf("blocked ask still pending: %+v", got)
	}
	if rec := h.do(http.MethodGet, "/v1/asks/"+askID, nil, driver); rec.Code != http.StatusNotFound {
		t.Fatalf("blocked ask detail: %d", rec.Code)
	}
	for _, path := range []string{"/v1/trips/" + occurrence + "/messages", "/v1/requests/" + requestID} {
		if rec := h.do(http.MethodGet, path, nil, stranger); rec.Code != http.StatusNotFound {
			t.Errorf("stranger GET %s = %d, want 404", path, rec.Code)
		}
	}
}

// TestScenario5RouteEditViaProtection covers the mutable route before a
// booking and the locked road after a booking exists.
func TestScenario5RouteEditViaProtection(t *testing.T) {
	spy := &osrmSpy{}
	h := newHarnessRoutedBy(t, spy.server(t, `{"code":"Ok","routes":[{"distance":26000,"duration":1500,"geometry":{"coordinates":[[25.80,40.85],[25.90,40.95],[26.00,40.85]]},"legs":[{"steps":[]}]}],"waypoints":[]}`).URL)
	h.seedTheCountry()
	driver, _ := h.signUp("+306901100051", "Οδηγός")
	h.becomeDriver(driver)
	day := h.clock.Now().Add(48 * time.Hour).Format("2006-01-02")
	base := map[string]any{
		"origin_lon": 25.80, "origin_lat": 40.85, "destination_lon": 26.00, "destination_lat": 40.85,
		"origin_label": "A", "destination_label": "B", "seats": 3, "kind": "oneoff", "oneoff_date": day,
		"depart_earliest": "07:30", "depart_latest": "08:00",
	}
	var created struct {
		TemplateID string `json:"template_id"`
	}
	if rec := h.do(http.MethodPost, "/v1/routes", base, driver); rec.Code != http.StatusCreated {
		t.Fatalf("publish: %d %s", rec.Code, rec.Body.String())
	} else {
		h.decode(rec, &created)
	}
	withVia := map[string]any{}
	for k, v := range base {
		withVia[k] = v
	}
	withVia["via"] = []float64{25.90, 40.95}
	if rec := h.do(http.MethodPut, "/v1/me/routes/"+created.TemplateID, withVia, driver); rec.Code != http.StatusOK {
		t.Fatalf("edit via before booking: %d %s", rec.Code, rec.Body.String())
	}
	var lon, lat float64
	h.mustQuery(`SELECT ST_X(via), ST_Y(via) FROM route_templates WHERE id = $1::uuid`, &lon, &lat, created.TemplateID)
	if lon != 25.90 || lat != 40.95 {
		t.Fatalf("stored via = (%v,%v)", lon, lat)
	}
	// A confirmed booking locks the road choice.
	_, _ = h.signUp("+306901100052", "Επιβάτης")
	passengerID := h.userID("+306901100052")
	var occ, req, ask string
	h.mustQuery(`INSERT INTO trip_occurrences (template_id, vehicle_id, service_date, depart_earliest, depart_latest, seats_total, seats_free, template_revision, route_geom, route_km, route_min, pricing_mode) SELECT id, vehicle_id, $2::date, $3, $4, 3, 2, revision, route_geom, route_km, route_min, pricing_mode FROM route_templates WHERE id = $1::uuid RETURNING id::text`, &occ, created.TemplateID, day, h.clock.Now().Add(48*time.Hour), h.clock.Now().Add(49*time.Hour))
	h.mustQuery(`INSERT INTO ride_requests (passenger_id, origin, destination, origin_label, destination_label, window_start, window_end, seats, kind, status) VALUES ($1::uuid, ST_SetSRID(ST_MakePoint(25.80,40.85),4326), ST_SetSRID(ST_MakePoint(26.00,40.85),4326), 'A','B',$2,$3,1,'open','matched') RETURNING id::text`, &req, passengerID, h.clock.Now().Add(47*time.Hour), h.clock.Now().Add(49*time.Hour))
	h.mustQuery(`INSERT INTO asks (request_id, occurrence_id, pickup_point, dropoff_point, detour_min, detour_km, suggested_price_eur, itinerary_version, status, expires_at) VALUES ($1::uuid,$2::uuid,ST_SetSRID(ST_MakePoint(25.80,40.85),4326),ST_SetSRID(ST_MakePoint(26.00,40.85),4326),0,0,1,0,'accepted',$3) RETURNING id::text`, &ask, req, occ, h.clock.Now().Add(48*time.Hour))
	h.mustExec(`INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur, pickup_point, dropoff_point) VALUES ($1::uuid,$2::uuid,$3::uuid,$4::uuid,1,1,ST_SetSRID(ST_MakePoint(25.80,40.85),4326),ST_SetSRID(ST_MakePoint(26.00,40.85),4326))`, occ, req, passengerID, ask)
	withVia["via"] = []float64{25.92, 40.96}
	if rec := h.do(http.MethodPut, "/v1/me/routes/"+created.TemplateID, withVia, driver); rec.Code != http.StatusConflict || h.errorCode(rec) != "route_via_changed" {
		t.Fatalf("edit via after booking: %d %s", rec.Code, rec.Body.String())
	}
}

func TestScenario6RetiredPhase4aSurface(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306901100061", "Χρήστης")
	for _, path := range []string{"/v1/weekend-plans", "/v1/arrangements", "/v1/bookings/00000000-0000-0000-0000-000000000000/repeat", "/v1/offers"} {
		if rec := h.do(http.MethodGet, path, nil, token); rec.Code != http.StatusNotFound {
			t.Errorf("GET %s = %d, want 404", path, rec.Code)
		}
	}
}
