package api_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"testing"

	"github.com/google/uuid"

	"carpool/internal/dispatch"
	"carpool/internal/guest"
	"carpool/internal/outbox"
	"carpool/internal/push"
)

type pushes struct{ sent []push.Notification }

func (p *pushes) Send(_ context.Context, n push.Notification) error {
	p.sent = append(p.sent, n)
	return nil
}

// queued is the guest notices in the outbox, as recipient ids of one event.
func (w *guestWorld) queued(event string) (out []uuid.UUID) {
	w.t.Helper()
	for _, m := range w.messages(event) {
		var p struct {
			Recipient uuid.UUID `json:"recipient_id"`
		}
		if err := json.Unmarshal(m.Payload, &p); err != nil {
			w.t.Fatal(err)
		}
		out = append(out, p.Recipient)
	}
	return out
}

func (w *guestWorld) messages(event string) (out []outbox.Message) {
	w.t.Helper()
	rows, err := w.pool.Query(context.Background(),
		`SELECT kind, payload, idempotency_key FROM outbox WHERE payload->>'event' = $1 ORDER BY id`, event)
	if err != nil {
		w.t.Fatal(err)
	}
	defer rows.Close()
	for rows.Next() {
		var m outbox.Message
		if err := rows.Scan(&m.Kind, &m.Payload, &m.IdempotencyKey); err != nil {
			w.t.Fatal(err)
		}
		out = append(out, m)
	}
	return out
}

func (w *guestWorld) userID(where string) (id uuid.UUID) {
	w.mustQuery(`SELECT id FROM users WHERE `+where, &id)
	return id
}

// deliver hands one queued message to the dispatcher with a phone on the
// driver, and says what was sent.
func (w *guestWorld) deliver(m outbox.Message, driver uuid.UUID) []push.Notification {
	w.t.Helper()
	w.mustExec(`INSERT INTO push_tokens (user_id, token, platform) VALUES ($1, $2, 'android')
		ON CONFLICT DO NOTHING`, driver, "tok-"+driver.String())
	s := &pushes{}
	r := dispatch.NewRouter(w.pool, w.clock, s, func(context.Context, uuid.UUID) error { return nil })
	if err := r.Handle(context.Background(), m); err != nil {
		w.t.Fatal(err)
	}
	return s.sent
}

func TestAWaitingGuestIsPushedToTheDriversWhoMaySeeIt(t *testing.T) {
	w := newGuestWorld(t)
	w.second()
	niko := w.userID(`phone = '+306900000041'`)
	b := w.browser("198.51.100.1")

	token := b.mustAsk(form("ride", w.ride.String()))
	if got := w.queued("guest_waiting"); !slices.Equal(got, []uuid.UUID{niko}) {
		t.Fatalf("a named departure pushes only its driver: %v", got)
	}
	// «Ρώτα και άλλους» tells the others, and nobody twice.
	if rec := b.send(http.MethodPost, "/g/"+token+"/others", url.Values{}); rec.Code != http.StatusSeeOther {
		t.Fatalf("others: %d", rec.Code)
	}
	got := w.queued("guest_waiting")
	if len(got) != 2 || got[0] != niko || got[1] == niko {
		t.Fatalf("after widening: %v", got)
	}

	m := w.messages("guest_waiting")[0]
	sent := w.deliver(m, niko)
	if len(sent) != 1 || sent[0].Data["event"] != "guest_waiting" || sent[0].Data["occurrence_id"] != w.ride.String() {
		t.Fatalf("delivered %+v", sent)
	}
	for _, never := range []string{"Γιώργος", "690000"} {
		if body := sent[0].Title + sent[0].Body; strings.Contains(body, never) {
			t.Fatalf("a lock screen says %q", body)
		}
	}
	// Somebody who muted notifications is not rung, also from the queue.
	w.mustExec(`UPDATE driver_profiles SET notifications_muted = true WHERE user_id = $1`, niko)
	if sent := w.deliver(m, niko); len(sent) != 0 {
		t.Fatalf("muted: %+v", sent)
	}
	w.mustExec(`UPDATE driver_profiles SET notifications_muted = false WHERE user_id = $1`, niko)
	// Nor is anybody once the guest has gone.
	if rec := b.send(http.MethodPost, "/g/"+token+"/cancel", url.Values{}); rec.Code != http.StatusSeeOther {
		t.Fatalf("cancel: %d", rec.Code)
	}
	if sent := w.deliver(m, niko); len(sent) != 0 {
		t.Fatalf("gone: %+v", sent)
	}
	if got := w.queued("guest_cancelled"); len(got) != 0 {
		t.Fatalf("cancelled before acceptance tells nobody: %v", got)
	}
}

func TestAMutedDriverIsNotQueued(t *testing.T) {
	w := newGuestWorld(t)
	w.mustExec(`UPDATE driver_profiles SET notifications_muted = true`)
	w.browser("198.51.100.1").mustAsk(form("ride", w.ride.String()))
	if got := w.queued("guest_waiting"); len(got) != 0 {
		t.Fatalf("queued %v", got)
	}
}

type tripGuests struct {
	Guests []map[string]any `json:"guests"`
}

func (w *guestWorld) onTrip(token string) tripGuests {
	w.t.Helper()
	rec := w.do(http.MethodGet, "/v1/trips/"+w.ride.String()+"/guests", nil, token)
	if rec.Code != http.StatusOK {
		w.t.Fatalf("trip guests: %d %s", rec.Code, rec.Body.String())
	}
	var out tripGuests
	w.decode(rec, &out)
	return out
}

func TestAnAcceptedGuestIsInTheDriversTripAndCancelling(t *testing.T) {
	w := newGuestWorld(t)
	maria := w.second()
	niko := w.userID(`phone = '+306900000041'`)
	b := w.browser("198.51.100.1")
	token := b.mustAsk(form("name", "Γιώργος Παπαδόπουλος", "ride", w.ride.String(), "seats", "2"))
	id := w.pending(w.driver).Requests[0].ID
	w.act(w.driver, id, "reveal", nil)
	if n := len(w.onTrip(w.driver).Guests); n != 0 {
		t.Fatalf("not accepted yet: %d", n)
	}
	code := guest.Code(token)
	if rec := w.act(w.driver, id, "accept", map[string]any{"code": code}); rec.Code != http.StatusNoContent {
		t.Fatalf("accept: %d %s", rec.Code, rec.Body.String())
	}

	got := w.onTrip(w.driver).Guests
	if len(got) != 1 || got[0]["name"] != "Γιώργος" || got[0]["seats"] != 2.0 ||
		got[0]["status"] != "accepted" || got[0]["phone"] != guestPhone {
		t.Fatalf("guests: %v", got)
	}
	// Only the driver of the departure.
	{
		rec := w.do(http.MethodGet, "/v1/trips/"+w.ride.String()+"/guests", nil, maria)
		if rec.Code != http.StatusNotFound {
			t.Fatalf("another account: %d %s", rec.Code, rec.Body.String())
		}
	}

	if rec := b.send(http.MethodPost, "/g/"+token+"/cancel", url.Values{}); rec.Code != http.StatusSeeOther {
		t.Fatalf("cancel: %d", rec.Code)
	}
	got = w.onTrip(w.driver).Guests
	if len(got) != 1 || got[0]["status"] != "cancelled" || got[0]["phone"] != nil {
		t.Fatalf("after cancelling: %v", got)
	}
	if r := w.queued("guest_cancelled"); !slices.Equal(r, []uuid.UUID{niko}) {
		t.Fatalf("cancel notice: %v", r)
	}
	sent := w.deliver(w.messages("guest_cancelled")[0], niko)
	if len(sent) != 1 || sent[0].Data["occurrence_id"] != w.ride.String() || sent[0].Data["event"] != "guest_cancelled" {
		t.Fatalf("delivered %+v", sent)
	}
}
