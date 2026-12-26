package store_test

import (
	"context"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"testing"
	"time"

	"carpool/internal/store"
)

// recorder keeps what was logged, so a test can read the ids a line carried.
type recorder struct {
	mu   sync.Mutex
	recs []map[string]string
}

func (r *recorder) Enabled(context.Context, slog.Level) bool { return true }
func (r *recorder) WithAttrs([]slog.Attr) slog.Handler       { return r }
func (r *recorder) WithGroup(string) slog.Handler            { return r }
func (r *recorder) Handle(_ context.Context, rec slog.Record) error {
	m := map[string]string{"msg": rec.Message}
	rec.Attrs(func(a slog.Attr) bool {
		m[a.Key] = fmt.Sprint(a.Value.Any())
		return true
	})
	r.mu.Lock()
	r.recs = append(r.recs, m)
	r.mu.Unlock()
	return nil
}

func (r *recorder) named(msg string) []map[string]string {
	r.mu.Lock()
	defer r.mu.Unlock()
	var out []map[string]string
	for _, m := range r.recs {
		if m["msg"] == msg {
			out = append(out, m)
		}
	}
	return out
}

// The last step of a booking's story: both people have confirmed the ride, and
// the log says so under the ids the rest of the story carries. Logged once the
// confirmation is committed, and only for a booking that became completed.
func TestACompletedBookingIsLoggedWithItsIds(t *testing.T) {
	w := newStatusWorld(t)
	occurrence := w.occurrence("scheduled", statusNow.Add(-3*time.Hour))
	request := w.openRequest("matched")
	booking := w.booking(request, occurrence, "confirmed", statusNow.Add(-24*time.Hour))
	ctx := context.Background()

	old := slog.Default()
	logs := &recorder{}
	slog.SetDefault(slog.New(logs))
	t.Cleanup(func() { slog.SetDefault(old) })

	if err := store.ConfirmTrip(ctx, w.pool, occurrence, w.driver, store.RoleDriver, statusNow, nil); err != nil {
		t.Fatalf("driver confirms: %v", err)
	}
	if got := logs.named("booking.completed"); len(got) != 0 {
		t.Fatalf("logged booking.completed with only one side confirmed: %v", got)
	}
	if err := store.ConfirmTrip(ctx, w.pool, occurrence, w.passenger, store.RolePassenger, statusNow, nil); err != nil {
		t.Fatalf("passenger confirms: %v", err)
	}

	got := logs.named("booking.completed")
	if len(got) != 1 {
		t.Fatalf("logged %d booking.completed, want 1: %v", len(got), logs.recs)
	}
	for field, want := range map[string]string{
		"booking_id": booking.String(), "occurrence_id": occurrence.String(),
		"request_id": request.String(), "trace_id": request.String(),
	} {
		if got[0][field] != want {
			t.Errorf("%s = %q, want %q", field, got[0][field], want)
		}
	}
	for k, v := range got[0] {
		if strings.Contains(v, "+30") || strings.Contains(strings.ToLower(k), "phone") {
			t.Errorf("a phone number reached the log: %s=%s", k, v)
		}
	}
}
