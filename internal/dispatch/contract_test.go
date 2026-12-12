package dispatch_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"reflect"
	"strings"
	"sync"
	"testing"

	"github.com/google/uuid"

	"carpool/internal/dispatch"
	"carpool/internal/notices"
	"carpool/internal/outbox"
)

// logCapture records what the dispatcher says through slog, so a test can ask
// which events it named and which ids and words it put on them.
type logCapture struct {
	mu   sync.Mutex
	recs []logRec
}

type logRec struct {
	msg   string
	attrs map[string]string
}

func (c *logCapture) Enabled(context.Context, slog.Level) bool { return true }
func (c *logCapture) WithAttrs([]slog.Attr) slog.Handler       { return c }
func (c *logCapture) WithGroup(string) slog.Handler            { return c }
func (c *logCapture) Handle(_ context.Context, r slog.Record) error {
	rec := logRec{msg: r.Message, attrs: map[string]string{}}
	r.Attrs(func(a slog.Attr) bool {
		rec.attrs[a.Key] = fmt.Sprint(a.Value.Any())
		return true
	})
	c.mu.Lock()
	c.recs = append(c.recs, rec)
	c.mu.Unlock()
	return nil
}

// capture swaps the default logger for the test and puts it back after.
func capture(t *testing.T) *logCapture {
	t.Helper()
	c := &logCapture{}
	old := slog.Default()
	slog.SetDefault(slog.New(c))
	t.Cleanup(func() { slog.SetDefault(old) })
	return c
}

func (c *logCapture) named(msg string) []logRec {
	c.mu.Lock()
	defer c.mu.Unlock()
	var out []logRec
	for _, r := range c.recs {
		if r.msg == msg {
			out = append(out, r)
		}
	}
	return out
}

func (c *logCapture) everything() string {
	c.mu.Lock()
	defer c.mu.Unlock()
	var b strings.Builder
	for _, r := range c.recs {
		b.WriteString(r.msg)
		for k, v := range r.attrs {
			b.WriteString(" " + k + "=" + v)
		}
		b.WriteString("\n")
	}
	return b.String()
}

// The device gets one flat string map for the four booking events, whatever
// the event, and "" for an id the event does not have. Checked on what the
// provider is handed, not on the outbox row: the row is not what the phone sees.
func TestTheBookingNoticesReachTheDeviceAsOneContract(t *testing.T) {
	request, booking, occurrence, ask := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	trip := notices.Trip{Occurrence: occurrence, Request: &request}
	str := func(id uuid.UUID) string { return id.String() }

	cases := []struct {
		name  string
		build func(to uuid.UUID) (outbox.Message, error)
		want  map[string]any
	}{
		{"booking_confirmed",
			func(to uuid.UUID) (outbox.Message, error) {
				return notices.Confirmation(to, booking, occurrence, request)
			},
			map[string]any{
				"version": "1", "event": "booking_confirmed", "idempotency_key": "booking_confirmed:" + str(booking),
				"request_id": str(request), "ask_id": "", "booking_id": str(booking),
				"occurrence_id": str(occurrence), "trace_id": str(request)}},
		{"booking_cancelled_for_passenger",
			func(to uuid.UUID) (outbox.Message, error) {
				return notices.BookingCancelledOn(notices.BookingCancelledForPassenger, to, booking, trip)
			},
			map[string]any{
				"version": "1", "event": "booking_cancelled_for_passenger", "idempotency_key": "booking_cancelled:" + str(booking),
				"request_id": str(request), "ask_id": "", "booking_id": str(booking),
				"occurrence_id": str(occurrence), "trace_id": str(request)}},
		{"booking_cancelled_for_driver",
			func(to uuid.UUID) (outbox.Message, error) {
				return notices.BookingCancelledOn(notices.BookingCancelledForDriver, to, booking, trip)
			},
			map[string]any{
				"version": "1", "event": "booking_cancelled_for_driver", "idempotency_key": "booking_cancelled:" + str(booking),
				"request_id": str(request), "ask_id": "", "booking_id": str(booking),
				"occurrence_id": str(occurrence), "trace_id": str(request)}},
		{"ask_created",
			func(to uuid.UUID) (outbox.Message, error) {
				return notices.Ask(to, ask, occurrence, request, 4, false)
			},
			map[string]any{
				"version": "1", "event": "ask_created", "idempotency_key": "ask:" + str(ask),
				"request_id": str(request), "ask_id": str(ask), "booking_id": "",
				"occurrence_id": str(occurrence), "trace_id": str(request)}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			pool, snd, user := newRouter(t)
			addToken(t, pool, user, "phone", false)
			msg, err := tc.build(user)
			if err != nil {
				t.Fatal(err)
			}
			if err := dispatch.NewRouter(pool, clk, snd, noAsk).Handle(context.Background(), msg); err != nil {
				t.Fatalf("Handle: %v", err)
			}
			if len(snd.sent) != 1 {
				t.Fatalf("delivered %d", len(snd.sent))
			}
			if !reflect.DeepEqual(snd.sent[0].Data, tc.want) {
				t.Errorf("device got\n  %v\nwant\n  %v", snd.sent[0].Data, tc.want)
			}
		})
	}
}

// Rows queued by the version running before the deploy are still in the outbox
// when this one starts reading them. They carry fewer ids, so the dispatcher
// fills the rest in from the booking or the ask rather than sending a phone a
// notice it cannot open.
func TestAnOldOutboxRowStillDispatchesWithTheMissingIdsFilledIn(t *testing.T) {
	w := newStrandedWorld(t)
	ctx := context.Background()
	var askID uuid.UUID
	if err := w.pool.QueryRow(ctx, `SELECT id FROM asks WHERE request_id = $1`, w.requestID).Scan(&askID); err != nil {
		t.Fatal(err)
	}
	addToken(t, w.pool, w.passengerID, "phone", false)

	marshal := func(v map[string]any) []byte {
		raw, err := json.Marshal(v)
		if err != nil {
			t.Fatal(err)
		}
		return raw
	}
	full := func(event string, key string, ids map[string]string) map[string]any {
		m := map[string]any{"version": "1", "event": event, "idempotency_key": key,
			"request_id": "", "ask_id": "", "booking_id": "", "occurrence_id": "", "trace_id": w.requestID.String()}
		for k, v := range ids {
			m[k] = v
		}
		return m
	}
	b, o, r, a := w.bookingID.String(), w.occurrenceID.String(), w.requestID.String(), askID.String()

	cases := []struct {
		name string
		msg  outbox.Message
		want map[string]any
	}{
		{"the confirmation as the last release wrote it",
			outbox.Message{Kind: "push", IdempotencyKey: "booking_confirmed:" + b,
				Payload: marshal(map[string]any{"booking_id": w.bookingID, "request_id": w.requestID, "passenger_id": w.passengerID})},
			full("booking_confirmed", "booking_confirmed:"+b, map[string]string{"booking_id": b, "request_id": r, "occurrence_id": o})},
		{"a cancellation that named only the booking",
			outbox.Message{Kind: "push", IdempotencyKey: "booking_cancelled:" + b,
				Payload: marshal(map[string]any{"event": "booking_cancelled_for_passenger", "recipient_id": w.passengerID, "booking_id": w.bookingID})},
			full("booking_cancelled_for_passenger", "booking_cancelled:"+b, map[string]string{"booking_id": b, "request_id": r, "occurrence_id": o})},
		{"an ask that named no request",
			outbox.Message{Kind: "push", IdempotencyKey: "ask:" + a,
				Payload: marshal(map[string]any{"ask_id": askID, "occurrence_id": w.occurrenceID, "driver_id": w.passengerID, "detour_min": 3.0})},
			full("ask_created", "ask:"+a, map[string]string{"ask_id": a, "request_id": r, "occurrence_id": o})},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			snd := &sender{errs: map[string]error{}}
			if err := dispatch.NewRouter(w.pool, clk, snd, noAsk).Handle(ctx, tc.msg); err != nil {
				t.Fatalf("Handle: %v", err)
			}
			if len(snd.sent) != 1 {
				t.Fatalf("delivered %d", len(snd.sent))
			}
			if !reflect.DeepEqual(snd.sent[0].Data, tc.want) {
				t.Errorf("device got\n  %v\nwant\n  %v", snd.sent[0].Data, tc.want)
			}
		})
	}
}

// The second attempt at a send is the same notice about the same booking. The
// retry is the outbox calling the router again with the same row, so what has
// to hold is that the router rebuilds the same correlation from it each time,
// in what it sends and in what it logs.
func TestBookingTraceSurvivesOutboxRetry(t *testing.T) {
	logs := capture(t)
	pool, snd, user := newRouter(t)
	addToken(t, pool, user, "phone-secret-token", false)
	request, booking, occurrence := uuid.New(), uuid.New(), uuid.New()
	msg, err := notices.Confirmation(user, booking, occurrence, request)
	if err != nil {
		t.Fatal(err)
	}
	r := dispatch.NewRouter(pool, clk, snd, noAsk)

	snd.errs["phone-secret-token"] = errors.New("provider timed out")
	if err := r.Handle(context.Background(), msg); err == nil || errors.Is(err, outbox.ErrPermanent) {
		t.Fatalf("first attempt returned %v, want a retryable failure", err)
	}
	delete(snd.errs, "phone-secret-token")
	if err := r.Handle(context.Background(), msg); err != nil {
		t.Fatalf("second attempt: %v", err)
	}

	if len(snd.sent) != 2 {
		t.Fatalf("sent %d times, want one per attempt", len(snd.sent))
	}
	for i, n := range snd.sent {
		for field, want := range map[string]string{
			"request_id": request.String(), "booking_id": booking.String(),
			"occurrence_id": occurrence.String(), "trace_id": request.String(), "ask_id": "",
		} {
			if n.Data[field] != want {
				t.Errorf("attempt %d: %s = %v, want %q", i+1, field, n.Data[field], want)
			}
		}
	}

	retry, accepted := logs.named("push.retry_scheduled"), logs.named("push.provider_accepted")
	if len(retry) != 1 || len(accepted) != 1 {
		t.Fatalf("logged %d retries and %d acceptances, want one each:\n%s", len(retry), len(accepted), logs.everything())
	}
	for _, rec := range []logRec{retry[0], accepted[0]} {
		for field, want := range map[string]string{
			"request_id": request.String(), "booking_id": booking.String(),
			"occurrence_id": occurrence.String(), "trace_id": request.String(), "ask_id": "",
			"event": "booking_confirmed",
		} {
			if rec.attrs[field] != want {
				t.Errorf("%s logged %s = %q, want %q", rec.msg, field, rec.attrs[field], want)
			}
		}
	}
	if strings.Contains(logs.everything(), "phone-secret-token") {
		t.Errorf("a push token reached the logs:\n%s", logs.everything())
	}
}

// Nobody to send to is not the provider taking the message. Retrying cannot
// conjure a device, so it is still not an error, but the log must not say the
// provider accepted anything.
func TestNoActivePushTokenIsLoggedAsNoTokenNotAsAcceptance(t *testing.T) {
	logs := capture(t)
	pool, snd, user := newRouter(t)
	addToken(t, pool, user, "retired-secret-token", true)
	request, booking, occurrence := uuid.New(), uuid.New(), uuid.New()
	msg, err := notices.Confirmation(user, booking, occurrence, request)
	if err != nil {
		t.Fatal(err)
	}

	if err := dispatch.NewRouter(pool, clk, snd, noAsk).Handle(context.Background(), msg); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	if len(snd.sent) != 0 {
		t.Fatalf("sent to %v with no live device", snd.tokens())
	}
	none := logs.named("push.no_token")
	if len(none) != 1 {
		t.Fatalf("logged %d push.no_token, want 1:\n%s", len(none), logs.everything())
	}
	if none[0].attrs["booking_id"] != booking.String() || none[0].attrs["trace_id"] != request.String() {
		t.Errorf("push.no_token lost its correlation: %v", none[0].attrs)
	}
	if got := logs.named("push.provider_accepted"); len(got) != 0 {
		t.Errorf("logged provider_accepted for a message nothing was sent for: %v", got)
	}
	if strings.Contains(logs.everything(), "retired-secret-token") {
		t.Errorf("a push token reached the logs:\n%s", logs.everything())
	}
}

// Account closure and suspension both write a cancellation that names only the
// booking, so its trace id is the booking's own. The dispatcher finds the
// request from the booking, and once it knows the request the notice is
// followed by that, as every other notice on the same booking is: the story of
// one request must not split in two at the cancellation.
func TestACancellationThatNamedOnlyTheBookingIsTracedByItsRequest(t *testing.T) {
	for _, event := range []notices.Event{notices.BookingCancelledForPassenger, notices.BookingCancelledForDriver} {
		t.Run(string(event), func(t *testing.T) {
			logs := capture(t)
			w := newStrandedWorld(t)
			addToken(t, w.pool, w.passengerID, "phone", false)
			msg, err := notices.BookingCancelled(event, w.passengerID, w.bookingID)
			if err != nil {
				t.Fatal(err)
			}
			var queued struct {
				Trace string `json:"trace_id"`
			}
			if err := json.Unmarshal(msg.Payload, &queued); err != nil || queued.Trace != w.bookingID.String() {
				t.Fatalf("producer shape changed: trace_id %q, err %v; the test assumes the booking", queued.Trace, err)
			}

			snd := &sender{errs: map[string]error{}}
			if err := dispatch.NewRouter(w.pool, clk, snd, noAsk).Handle(context.Background(), msg); err != nil {
				t.Fatalf("Handle: %v", err)
			}
			if len(snd.sent) != 1 {
				t.Fatalf("delivered %d", len(snd.sent))
			}
			d := snd.sent[0].Data
			if d["request_id"] != w.requestID.String() {
				t.Fatalf("request_id = %v, want the booking's request %s", d["request_id"], w.requestID)
			}
			if d["trace_id"] != w.requestID.String() {
				t.Errorf("trace_id = %v, want the request %s, not the booking", d["trace_id"], w.requestID)
			}
			accepted := logs.named("push.provider_accepted")
			if len(accepted) != 1 || accepted[0].attrs["trace_id"] != w.requestID.String() {
				t.Errorf("logged trace_id %v, want the request %s", accepted, w.requestID)
			}
		})
	}
}
