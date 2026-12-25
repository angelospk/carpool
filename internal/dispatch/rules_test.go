package dispatch_test

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"github.com/google/uuid"

	"carpool/internal/outbox"
)

// The marker is written before the rule's answer. While the ask is still
// pending the question is held back and retried, not thrown away: a refused
// answer takes the marker back and the driver must then be asked.
func TestAQuestionARuleIsAnsweringIsHeldNotLost(t *testing.T) {
	w := newStrandedWorld(t)
	ctx := context.Background()
	var askID, driverID uuid.UUID
	if err := w.pool.QueryRow(ctx, `UPDATE asks SET status = 'pending' RETURNING id`).Scan(&askID); err != nil {
		t.Fatal(err)
	}
	if err := w.pool.QueryRow(ctx, `SELECT id FROM users WHERE phone <> '+306900000055'`).Scan(&driverID); err != nil {
		t.Fatal(err)
	}
	mark := func(at time.Time) {
		if _, err := w.pool.Exec(ctx, `INSERT INTO ask_rule_answers (ask_id, action, answered_at)
			VALUES ($1, 'yes', $2) ON CONFLICT (ask_id) DO UPDATE SET answered_at = $2`, askID, at); err != nil {
			t.Fatal(err)
		}
	}
	payload, err := json.Marshal(map[string]any{"ask_id": askID, "driver_id": driverID, "detour_min": 5.0})
	if err != nil {
		t.Fatal(err)
	}
	ask := func() error {
		return w.router.Handle(ctx, outbox.Message{Kind: "push", Payload: payload, IdempotencyKey: "ask:held"})
	}

	mark(clk.Now())
	if ask() == nil {
		t.Fatal("a question being answered was dropped, want a retry")
	}
	// Left behind by a crash: the ask still waits, so the driver hears of it.
	mark(clk.Now().Add(-time.Hour))
	if err := ask(); err != nil {
		t.Fatalf("an old marker on a pending ask: %v", err)
	}
	if _, err := w.pool.Exec(ctx, `UPDATE asks SET status = 'accepted'`); err != nil {
		t.Fatal(err)
	}
	mark(clk.Now())
	if err := ask(); err != nil {
		t.Fatalf("an answered ask: %v", err)
	}
}
