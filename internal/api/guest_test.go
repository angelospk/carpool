package api_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"

	"carpool/internal/guest"
	"carpool/internal/jobs"
)

const guestPhone = "+306900000002"

type guestWorld struct {
	*harness
	svc    *guest.Service
	driver string
	ride   uuid.UUID
}

// newGuestWorld is one driver open to people outside the app, leaving in two
// hours from a stop with a QR.
func newGuestWorld(t *testing.T) *guestWorld {
	t.Helper()
	h := newHarness(t)
	ride := h.anotherDriverOnTheRoad(t)
	driver, _ := h.signUp("+306900000041", "Νίκος")
	h.putPrivacy(t, driver, map[string]any{"seen_layer": 4})
	h.mustExec(`UPDATE users SET name = 'Νίκος Παπ', gender = 'male' WHERE id = ` + theDriver)
	h.mustExec(`UPDATE vehicles SET colour = 'Κόκκινο' WHERE owner_id = ` + theDriver)
	h.mustExec(`UPDATE trip_occurrences SET depart_earliest = $2, depart_latest = $2, own_price_eur = 7 WHERE id = $1`,
		ride, h.clock.Now().Add(2*time.Hour))
	svc := &guest.Service{Pool: h.pool, Clock: h.clock, Location: testLocation()}
	if _, err := svc.CreateStop(context.Background(), "ktel", "Αλεξανδρούπολη", 40.85, 25.80); err != nil {
		t.Fatal(err)
	}
	return &guestWorld{harness: h, svc: svc, driver: driver, ride: ride}
}

// browser is one phone's browser: its cookie and its address.
type browser struct {
	w       *guestWorld
	cookie  *http.Cookie
	headers map[string]string
}

func (w *guestWorld) browser(ip string) *browser {
	b := &browser{w: w, headers: map[string]string{"X-Real-IP": ip}}
	rec := b.get("/s/ktel")
	for _, c := range rec.Result().Cookies() {
		if c.Name == "gd" {
			b.cookie = c
		}
	}
	if b.cookie == nil || !b.cookie.HttpOnly {
		w.t.Fatalf("no device cookie: %v", rec.Result().Cookies())
	}
	return b
}

func (b *browser) send(method, path string, form url.Values) *httptest.ResponseRecorder {
	var req *http.Request
	if form == nil {
		req = httptest.NewRequest(method, path, nil)
	} else {
		req = httptest.NewRequest(method, path, strings.NewReader(form.Encode()))
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	if b.cookie != nil {
		req.AddCookie(b.cookie)
	}
	for k, v := range b.headers {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	b.w.router.ServeHTTP(rec, req)
	return rec
}

func (b *browser) get(path string) *httptest.ResponseRecorder {
	return b.send(http.MethodGet, path, nil)
}

var hiddenToken = regexp.MustCompile(`name="token" value="([^"]+)"`)

func form(kv ...string) url.Values {
	v := url.Values{"name": {"Γιώργος"}, "phone": {"690 000 0002"}, "seats": {"1"}, "to": {"Φέρες"}, "until": {"18:00"}}
	for i := 0; i < len(kv); i += 2 {
		v.Set(kv[i], kv[i+1])
	}
	return v
}

// ask walks the two buttons of the form and returns the page's token and the
// answer to the second.
func (b *browser) ask(v url.Values) (string, *httptest.ResponseRecorder) {
	b.w.t.Helper()
	first := b.send(http.MethodPost, "/s/ktel/ask", v)
	m := hiddenToken.FindStringSubmatch(first.Body.String())
	if m == nil {
		return "", first
	}
	v.Set("token", m[1])
	second := b.send(http.MethodPost, "/s/ktel/ask", v)
	v.Del("token")
	return m[1], second
}

func (b *browser) mustAsk(v url.Values) string {
	b.w.t.Helper()
	token, rec := b.ask(v)
	if rec.Code != http.StatusSeeOther || rec.Header().Get("Location") != "/g/"+token {
		b.w.t.Fatalf("ask: %d %s", rec.Code, rec.Body.String())
	}
	return token
}

type guestList struct {
	Requests []struct {
		ID       string   `json:"id"`
		Name     string   `json:"name"`
		Revealed bool     `json:"revealed"`
		Amount   *float64 `json:"amount_eur"`
	} `json:"requests"`
}

func (w *guestWorld) pending(token string) guestList {
	w.t.Helper()
	rec := w.do(http.MethodGet, "/v1/guest/requests", nil, token)
	if rec.Code != http.StatusOK {
		w.t.Fatalf("pending: %d %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), "690000") {
		w.t.Fatalf("the list carries a phone: %s", rec.Body.String())
	}
	var out guestList
	w.decode(rec, &out)
	return out
}

func (w *guestWorld) act(token, id, what string, body any) *httptest.ResponseRecorder {
	return w.do(http.MethodPost, "/v1/guest/requests/"+id+"/"+what, body, token)
}

func (w *guestWorld) seatsFree() (n int) {
	w.mustQuery(`SELECT seats_free FROM trip_occurrences WHERE id = $1`, &n, w.ride)
	return n
}

func wrong(code string) string {
	if code == "0000" {
		return "1111"
	}
	return "0000"
}

func TestGuestFromTheQRToASeat(t *testing.T) {
	w := newGuestWorld(t)
	b := w.browser("198.51.100.1")

	rec := b.get("/s/ktel")
	page := rec.Body.String()
	for _, want := range []string{"Πού πας από εδώ;", "17:00", "Φέρες", "3 θέσεις, έως 7 €", "Ζήτησε θέση στις 17:00", "Ρώτα όποιον περνά"} {
		if !strings.Contains(page, want) {
			t.Errorf("stop page lacks %q", want)
		}
	}
	for _, never := range []string{"Νίκος", "XYZ", "ΚΤΕΛ", "<script"} {
		if strings.Contains(page, never) {
			t.Errorf("stop page shows %q", never)
		}
	}
	csp := rec.Header().Get("Content-Security-Policy")
	if !strings.Contains(csp, "form-action 'self'") || strings.Contains(csp, "script-src") {
		t.Errorf("csp = %q", csp)
	}

	token := b.mustAsk(form("ride", w.ride.String()))
	code := guest.Code(token)
	digits := func(s string) string {
		out := ""
		for _, m := range regexp.MustCompile(`<span>(\d)</span>`).FindAllStringSubmatch(s, -1) {
			out += m[1]
		}
		return out
	}
	page = b.get("/g/" + token).Body.String()
	if digits(page) != code || !strings.Contains(page, "Ρωτάμε τον οδηγό") || strings.Contains(page, "XYZ") {
		t.Fatalf("waiting page: %s", page)
	}

	list := w.pending(w.driver)
	if len(list.Requests) != 1 || list.Requests[0].Name != "Γιώργος" || list.Requests[0].Revealed || *list.Requests[0].Amount != 7 {
		t.Fatalf("pending = %+v", list)
	}
	id := list.Requests[0].ID
	if rec := w.act(w.driver, id, "accept", map[string]any{"code": code}); rec.Code != http.StatusNotFound {
		t.Fatalf("accept before talking: %d", rec.Code)
	}
	for range 2 {
		rec := w.act(w.driver, id, "reveal", nil)
		if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), guestPhone) {
			t.Fatalf("reveal: %d %s", rec.Code, rec.Body.String())
		}
	}
	var reveals int
	w.mustQuery(`SELECT count(*) FROM guest_reveals`, &reveals)
	if reveals != 2 {
		t.Fatalf("%d reveals logged", reveals)
	}
	if list := w.pending(w.driver); len(list.Requests) != 1 || !list.Requests[0].Revealed {
		t.Fatalf("own claimed request is gone: %+v", list)
	}
	page = b.get("/g/" + token).Body.String()
	if !strings.Contains(page, "Σε παίρνει τηλέφωνο") || strings.Contains(page, "XYZ") || strings.Contains(page, "Νίκος") {
		t.Fatalf("contacted page: %s", page)
	}

	if rec := w.act(w.driver, id, "accept", map[string]any{"code": wrong(code)}); w.errorCode(rec) != "guest_code" {
		t.Fatalf("wrong code: %d %s", rec.Code, rec.Body.String())
	}
	if rec := w.act(w.driver, id, "accept", map[string]any{"code": code}); rec.Code != http.StatusNoContent {
		t.Fatalf("accept: %d %s", rec.Code, rec.Body.String())
	}
	if n := w.seatsFree(); n != 2 {
		t.Fatalf("seats free = %d", n)
	}
	page = b.get("/g/" + token).Body.String()
	for _, want := range []string{"Έρχεται ο Νίκος στις 17:00", "Κόκκινο ", "XYZ-9876", "sms:?&amp;body="} {
		if !strings.Contains(page, want) {
			t.Errorf("accepted page lacks %q in %s", want, page)
		}
	}

	// Somebody who keeps to women is not put in a car with an unknown rider.
	w.signUp("+306900000050", "Άννα")
	allowed := func() (ok bool) {
		w.mustQuery(`SELECT ride_allowed(`+theDriver+`, (SELECT id FROM users WHERE phone = '+306900000050'), $1, NULL)`, &ok, w.ride)
		return ok
	}
	w.mustExec(`UPDATE users SET gender = 'female' WHERE phone IN ('+306900000041','+306900000050')`)
	w.mustExec(`UPDATE users SET women_only = true WHERE phone = '+306900000050'`)
	if allowed() {
		t.Fatal("a women only passenger was admitted beside a guest")
	}

	if rec := b.send(http.MethodPost, "/g/"+token+"/cancel", url.Values{}); rec.Code != http.StatusSeeOther {
		t.Fatalf("cancel: %d %s", rec.Code, rec.Body.String())
	}
	if n := w.seatsFree(); n != 3 {
		t.Fatalf("seat not returned: %d", n)
	}
	if rec := b.send(http.MethodPost, "/g/"+token+"/cancel", url.Values{}); rec.Code != http.StatusNotFound || w.seatsFree() != 3 {
		t.Fatalf("cancelling twice: %d, %d seats", rec.Code, w.seatsFree())
	}
}

func TestOnlyOpenDriversTakeGuests(t *testing.T) {
	for name, close := range map[string]string{
		"layer 3":            `UPDATE user_privacy SET seen_layer = 3`,
		"verified only":      `UPDATE user_privacy SET verified_only = true`,
		"women only":         `UPDATE users SET women_only = true, gender = 'female' WHERE id = ` + theDriver,
		"allies only":        `UPDATE user_privacy SET ally = true, allies_only = true`,
		"route says layer 2": `UPDATE route_templates SET visibility = '{"layer":2}'`,
		"rider women only": `WITH u AS (UPDATE users SET women_only = true, gender = 'female' WHERE phone = '+306900000050' RETURNING id),
			r AS (INSERT INTO ride_requests (passenger_id, origin, destination, window_start, window_end, kind, status)
				SELECT id, ST_SetSRID(ST_MakePoint(25.82,40.85),4326), ST_SetSRID(ST_MakePoint(25.98,40.85),4326), now(), now()+interval '1 hour', 'open', 'matched' FROM u RETURNING id, passenger_id),
			a AS (INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km, pickup_point, dropoff_point, suggested_price_eur, itinerary_version, status, expires_at)
				SELECT r.id, o.id, 1, 1, ST_StartPoint(o.route_geom), ST_EndPoint(o.route_geom), 1, 0, 'accepted', now() FROM r, trip_occurrences o RETURNING id, occurrence_id)
			INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur, pickup_point, dropoff_point)
			SELECT a.occurrence_id, r.id, r.passenger_id, a.id, 1, 1, ST_SetSRID(ST_MakePoint(25.82,40.85),4326), ST_SetSRID(ST_MakePoint(25.98,40.85),4326) FROM a, r`,
	} {
		t.Run(name, func(t *testing.T) {
			w := newGuestWorld(t)
			w.signUp("+306900000050", "Άννα")
			b := w.browser("198.51.100.1")
			b.mustAsk(form())
			id := w.pending(w.driver).Requests[0].ID
			w.mustExec(close)
			if page := b.get("/s/ktel").Body.String(); strings.Contains(page, "17:00") {
				t.Error("still in the public list")
			}
			if n := len(w.pending(w.driver).Requests); n != 0 {
				t.Errorf("still asked: %d", n)
			}
			if rec := w.act(w.driver, id, "reveal", nil); rec.Code != http.StatusNotFound {
				t.Errorf("reveal: %d %s", rec.Code, rec.Body.String())
			}
			// Naming the departure does not get round it.
			other := w.browser("198.51.100.2")
			if _, rec := other.ask(form("ride", w.ride.String(), "phone", "690 000 0003")); rec.Code == http.StatusSeeOther {
				t.Error("a chosen departure was accepted")
			}
		})
	}
}

// second is another open driver leaving from the same stop.
func (w *guestWorld) second() string {
	w.t.Helper()
	token, _ := w.signUp("+306900000042", "Μαρία")
	w.putPrivacy(w.t, token, map[string]any{"seen_layer": 4})
	w.mustExec(`INSERT INTO driver_profiles (user_id, car_model, car_plate)
		SELECT id, 'Clio', 'AAA-1111' FROM users WHERE phone = '+306900000042'`)
	w.mustExec(`INSERT INTO vehicles (owner_id, make, model, fuel, consumption_l_100km, consumption_source, plate, is_default)
		SELECT id, 'Renault', 'Clio', 'petrol', 5, 'band', 'AAA-1111', true FROM users WHERE phone = '+306900000042'`)
	w.mustExec(`WITH me AS (SELECT u.id, v.id AS vehicle FROM users u JOIN vehicles v ON v.owner_id = u.id WHERE u.phone = '+306900000042'),
		t AS (INSERT INTO route_templates (driver_id, vehicle_id, origin, destination, origin_label, destination_label, route_geom, route_km, route_min, seats, osrm_data_version)
			SELECT me.id, me.vehicle, o.origin, o.destination, o.origin_label, o.destination_label, o.route_geom, o.route_km, o.route_min, 3, 'test' FROM me, route_templates o
			RETURNING id, vehicle_id)
		INSERT INTO trip_occurrences (template_id, vehicle_id, service_date, depart_earliest, depart_latest, seats_total, seats_free, template_revision, route_geom, route_km, route_min, pricing_mode)
		SELECT t.id, t.vehicle_id, o.service_date, o.depart_earliest, o.depart_latest, 3, 3, 1, o.route_geom, o.route_km, o.route_min, 'free' FROM t, trip_occurrences o`)
	return token
}

func TestAChosenDepartureAsksOnlyItsDriver(t *testing.T) {
	w := newGuestWorld(t)
	maria := w.second()
	b := w.browser("198.51.100.1")
	token := b.mustAsk(form("ride", w.ride.String()))
	if n := len(w.pending(maria).Requests); n != 0 {
		t.Fatalf("another driver sees it: %d", n)
	}
	id := w.pending(w.driver).Requests[0].ID
	for _, what := range []string{"reveal", "decline"} {
		if rec := w.act(maria, id, what, nil); rec.Code != http.StatusNotFound {
			t.Fatalf("%s by another driver: %d", what, rec.Code)
		}
	}
	// «Ρώτα και άλλους» opens it up.
	if rec := b.send(http.MethodPost, "/g/"+token+"/others", url.Values{}); rec.Code != http.StatusSeeOther {
		t.Fatalf("others: %d", rec.Code)
	}
	if n := len(w.pending(maria).Requests); n != 1 {
		t.Fatalf("after widening: %d", n)
	}
}

func TestDecliningTakesNothingAway(t *testing.T) {
	w := newGuestWorld(t)
	maria := w.second()
	b := w.browser("198.51.100.1")

	named := b.mustAsk(form("ride", w.ride.String()))
	id := w.pending(w.driver).Requests[0].ID
	w.act(w.driver, id, "reveal", nil)
	if rec := w.act(w.driver, id, "decline", nil); rec.Code != http.StatusNoContent {
		t.Fatalf("decline: %d %s", rec.Code, rec.Body.String())
	}
	if w.seatsFree() != 3 || !strings.Contains(b.get("/g/"+named).Body.String(), "Δεν κανονίστηκε") {
		t.Fatal("a declined departure request")
	}

	b.mustAsk(form())
	id = w.pending(w.driver).Requests[0].ID
	w.act(w.driver, id, "reveal", nil)
	if n := len(w.pending(maria).Requests); n != 0 {
		t.Fatal("two drivers hold one guest")
	}
	if rec := w.act(maria, id, "reveal", nil); rec.Code != http.StatusNotFound {
		t.Fatalf("second reveal: %d", rec.Code)
	}
	w.act(w.driver, id, "decline", nil)
	if len(w.pending(w.driver).Requests) != 0 || len(w.pending(maria).Requests) != 1 {
		t.Fatal("an open request goes back to the others only")
	}
}

func TestTheCodeCannotBeGuessedInParallel(t *testing.T) {
	w := newGuestWorld(t)
	b := w.browser("198.51.100.1")
	code := guest.Code(b.mustAsk(form()))
	id := w.pending(w.driver).Requests[0].ID
	w.act(w.driver, id, "reveal", nil)

	var wg sync.WaitGroup
	var mu sync.Mutex
	answers := map[string]int{}
	for range 20 {
		wg.Go(func() {
			rec := w.act(w.driver, id, "accept", map[string]any{"code": wrong(code)})
			mu.Lock()
			defer mu.Unlock()
			answers[w.errorCode(rec)]++
		})
	}
	wg.Wait()
	var tried int
	w.mustQuery(`SELECT wrong_codes FROM guest_requests`, &tried)
	if tried != 5 || answers["guest_code"] != 5 {
		t.Fatalf("%d counted, answers %v", tried, answers)
	}
	if rec := w.act(w.driver, id, "accept", map[string]any{"code": code}); rec.Code == http.StatusNoContent || w.seatsFree() != 3 {
		t.Fatalf("the right code after five wrong ones: %d", rec.Code)
	}
}

func TestTheLastSeatGoesOnce(t *testing.T) {
	w := newGuestWorld(t)
	b := w.browser("198.51.100.1")
	code := guest.Code(b.mustAsk(form()))
	id := w.pending(w.driver).Requests[0].ID
	w.act(w.driver, id, "reveal", nil)
	w.mustExec(`UPDATE trip_occurrences SET seats_free = 0`)
	rec := w.act(w.driver, id, "accept", map[string]any{"code": code})
	if rec.Code != http.StatusConflict {
		t.Fatalf("no seats: %d %s", rec.Code, rec.Body.String())
	}
	w.mustExec(`UPDATE trip_occurrences SET seats_free = 1`)
	var wg sync.WaitGroup
	for range 5 {
		wg.Go(func() { w.act(w.driver, id, "accept", map[string]any{"code": code}) })
	}
	wg.Wait()
	var accepted int
	w.mustQuery(`SELECT count(*) FROM guest_requests WHERE status = 'accepted'`, &accepted)
	if accepted != 1 || w.seatsFree() != 0 {
		t.Fatalf("accepted %d, seats %d", accepted, w.seatsFree())
	}
}

func TestOneOpenRequestAndTheDailyLimits(t *testing.T) {
	w := newGuestWorld(t)
	b := w.browser("198.51.100.1")

	// No cookie, no request: that is also what a form from another site is.
	bare := &browser{w: w}
	if _, rec := bare.ask(form()); rec.Code != http.StatusSeeOther {
		var n int
		w.mustQuery(`SELECT count(*) FROM guest_requests`, &n)
		if n != 0 {
			t.Fatal("a request without the cookie was filed")
		}
	} else {
		t.Fatal("a request without the cookie was filed")
	}

	// The same number from many browsers at once.
	browsers := make([]*browser, 6)
	for i := range browsers {
		browsers[i] = w.browser("198.51.100.7")
	}
	var wg sync.WaitGroup
	for _, x := range browsers {
		wg.Go(func() { x.ask(form("phone", "+30 690 000 0009")) })
	}
	wg.Wait()
	var n int
	w.mustQuery(`SELECT count(*) FROM guest_requests WHERE phone = '+306900000009'`, &n)
	if n != 1 {
		t.Fatalf("%d open requests for one phone", n)
	}

	b.mustAsk(form())
	if _, rec := b.ask(form("phone", "690 000 0003")); rec.Code != http.StatusConflict {
		t.Fatalf("second on one device: %d", rec.Code)
	}

	cancel := func(token string) { b.send(http.MethodPost, "/g/"+token+"/cancel", url.Values{}) }
	w.mustExec(`UPDATE guest_requests SET status = 'cancelled'`)
	for i := range 4 {
		cancel(b.mustAsk(form()))
		_ = i
	}
	if _, rec := b.ask(form()); rec.Code != http.StatusTooManyRequests {
		t.Fatalf("sixth today: %d", rec.Code)
	}

	// A forged forwarding header is not an address.
	w.mustExec(`DELETE FROM guest_requests`)
	spoof := w.browser("")
	spoof.headers = map[string]string{"X-Forwarded-For": "203.0.113.9", "User-Agent": "x"}
	spoof.mustAsk(form())
	w.mustQuery(`SELECT count(*) FROM guest_requests WHERE ip = '203.0.113.9'`, &n)
	if n != 0 {
		t.Fatal("X-Forwarded-For was believed")
	}

	// And the next day the slot and the count are free again.
	w.clock.Advance(26 * time.Hour)
	spoof.mustAsk(form())
}

func TestGuestPhonesGoTheNextDay(t *testing.T) {
	w := newGuestWorld(t)
	b := w.browser("198.51.100.1")
	code := guest.Code(b.mustAsk(form()))
	id := w.pending(w.driver).Requests[0].ID
	w.act(w.driver, id, "reveal", nil)
	w.act(w.driver, id, "accept", map[string]any{"code": code})
	reported := w.browser("198.51.100.2").mustAsk(form("phone", "690 000 0003"))
	if rec := b.send(http.MethodPost, "/g/"+reported+"/report", url.Values{"reason": {"δεν ήρθε"}}); rec.Code != http.StatusOK {
		t.Fatalf("report: %d %s", rec.Code, rec.Body.String())
	}
	w.browser("198.51.100.3").mustAsk(form("phone", "690 000 0004"))

	run := func() (phones, rows int) {
		if err := jobs.NewJanitor(w.pool, w.clock).Run(context.Background()); err != nil {
			t.Fatal(err)
		}
		w.mustQuery(`SELECT count(phone), count(*) FROM guest_requests`, &phones, &rows)
		return phones, rows
	}
	if phones, rows := run(); phones != 3 || rows != 3 {
		t.Fatalf("same day: %d phones, %d rows", phones, rows)
	}
	w.clock.Advance(24 * time.Hour)
	// The reported one keeps its phone, the taken seat keeps only its row.
	if phones, rows := run(); phones != 1 || rows != 2 {
		t.Fatalf("next day: %d phones, %d rows", phones, rows)
	}
	if w.seatsFree() != 2 {
		t.Fatal("the janitor moved a seat")
	}
}
