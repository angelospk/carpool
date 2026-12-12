package dispatch_test

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"carpool/internal/dispatch"
	"carpool/internal/notices"
	"carpool/internal/outbox"
)

// A provider's error text can quote the device token it rejected (Expo does:
// its ticket messages name the ExponentPushToken). The router's return value
// is logged by the outbox and stored in outbox.last_error, so whatever it
// returns is as public as a log line. What the router returns says what kind
// of failure it was, never what the provider said.
func TestAProviderErrorNeverCarriesItsTextOrTheTokenOutOfTheRouter(t *testing.T) {
	const secret = "ExponentPushToken[SECRET-DEVICE-TOKEN]"
	rejected := fmt.Errorf("%w: expo ticket error: %s is not a valid push token", outbox.ErrPermanent, secret)

	cases := []struct {
		name      string
		errs      map[string]error
		wantRetry bool // retried later, rather than dead-lettered
	}{
		{"a transient failure", map[string]error{
			"phone": errors.New("push: expo returned 503: " + secret),
		}, true},
		{"a permanent rejection", map[string]error{
			"phone": rejected,
		}, false},
		{"a permanent rejection beside a transient one", map[string]error{
			"phone":  rejected,
			"tablet": errors.New("push: request failed: " + secret),
		}, true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			logs := capture(t)
			pool, snd, user := newRouter(t)
			addToken(t, pool, user, "phone", false)
			if _, ok := tc.errs["tablet"]; ok {
				addToken(t, pool, user, "tablet", false)
			}
			for tok, err := range tc.errs {
				snd.errs[tok] = err
			}
			request, booking, occurrence := uuid.New(), uuid.New(), uuid.New()
			msg, err := notices.Confirmation(user, booking, occurrence, request)
			if err != nil {
				t.Fatal(err)
			}
			r := dispatch.NewRouter(pool, clk, snd, noAsk)

			// What Handle returns.
			got := r.Handle(context.Background(), msg)
			if got == nil {
				t.Fatal("Handle succeeded though every device failed")
			}
			if strings.Contains(got.Error(), secret) || strings.Contains(got.Error(), "ExponentPushToken") ||
				strings.Contains(got.Error(), "expo") {
				t.Errorf("the provider's words came out of the router: %v", got)
			}
			if permanent := errors.Is(got, outbox.ErrPermanent); permanent == tc.wantRetry {
				t.Errorf("errors.Is(ErrPermanent) = %v, want %v: the classification changed", permanent, !tc.wantRetry)
			}

			// What the outbox does with it: logs it, stores it, schedules it.
			ctx := context.Background()
			if err := outbox.Enqueue(ctx, pool, msg, clk.Now()); err != nil {
				t.Fatalf("Enqueue: %v", err)
			}
			if _, err := outbox.NewDispatcher(pool, clk, r).DispatchOnce(ctx); err != nil {
				t.Fatalf("DispatchOnce: %v", err)
			}
			var lastError *string
			var deadAt *time.Time
			if err := pool.QueryRow(ctx,
				`SELECT last_error, dead_at FROM outbox WHERE idempotency_key = $1`, msg.IdempotencyKey,
			).Scan(&lastError, &deadAt); err != nil {
				t.Fatalf("reading the outbox row: %v", err)
			}
			if lastError == nil || *lastError == "" {
				t.Error("the failure left no last_error to diagnose it by")
			} else if strings.Contains(*lastError, "ExponentPushToken") || strings.Contains(*lastError, secret) {
				t.Errorf("the token reached outbox.last_error: %q", *lastError)
			}
			if (deadAt == nil) != tc.wantRetry {
				t.Errorf("dead_at set = %v, want %v", deadAt != nil, !tc.wantRetry)
			}
			if all := logs.everything(); strings.Contains(all, "ExponentPushToken") || strings.Contains(all, secret) {
				t.Errorf("the token reached the logs:\n%s", all)
			}
		})
	}
}
