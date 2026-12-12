package asks_test

import (
	"context"
	"fmt"
	"log/slog"
	"sync"
	"testing"
)

// logRecorder keeps what was logged, in order, so a test can read the ids a
// line carried and which line came first.
type logRecorder struct {
	mu   sync.Mutex
	recs []map[string]string
}

func (r *logRecorder) Enabled(context.Context, slog.Level) bool { return true }
func (r *logRecorder) WithAttrs([]slog.Attr) slog.Handler       { return r }
func (r *logRecorder) WithGroup(string) slog.Handler            { return r }
func (r *logRecorder) Handle(_ context.Context, rec slog.Record) error {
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

func (r *logRecorder) index(msg string) (int, map[string]string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	for i, m := range r.recs {
		if m["msg"] == msg {
			return i, m
		}
	}
	return -1, nil
}

// The trace of a booking starts at the match: the log says which request met
// which departure before the ask that follows from it exists.
func TestAskNextLogsTheMatchBeforeTheAsk(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `DELETE FROM asks`)
	mustExec(t, f, `UPDATE ride_requests SET status = 'open'`)

	logs := &logRecorder{}
	old := slog.Default()
	slog.SetDefault(slog.New(logs))
	t.Cleanup(func() { slog.SetDefault(old) })

	askID, err := f.matcher().AskNext(context.Background(), f.requestID)
	if err != nil {
		t.Fatalf("AskNext: %v", err)
	}

	at, selected := logs.index("match.selected")
	if selected == nil {
		t.Fatalf("no match.selected logged: %v", logs.recs)
	}
	for field, want := range map[string]string{
		"request_id": f.requestID.String(), "occurrence_id": f.occurrenceID.String(),
		"trace_id": f.requestID.String(),
	} {
		if selected[field] != want {
			t.Errorf("match.selected %s = %q, want %q", field, selected[field], want)
		}
	}
	if after, created := logs.index("ask.created"); created == nil || created["ask_id"] != askID.String() || after < at {
		t.Errorf("ask.created = %v at %d; want it logged after match.selected at %d", created, after, at)
	}
}
