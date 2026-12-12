package api_test

import (
	"net/http"
	"testing"
)

func (h *harness) registerToken(access, token string) {
	h.t.Helper()
	rec := h.do(http.MethodPut, "/v1/me/push-token", map[string]any{"token": token, "platform": "android"}, access)
	if rec.Code != http.StatusNoContent {
		h.t.Fatalf("PUT push-token = %d: %s", rec.Code, rec.Body.String())
	}
}

// tokenState is who holds a token and whether it can still be pushed to.
func (h *harness) tokenState(token string) (owner string, live bool, found bool) {
	h.t.Helper()
	var n int
	h.mustQuery(`SELECT count(*)::int FROM push_tokens WHERE token = $1`, &n, token)
	if n == 0 {
		return "", false, false
	}
	h.mustQuery(`SELECT user_id::text FROM push_tokens WHERE token = $1`, &owner, token)
	h.mustQuery(`SELECT disabled_at IS NULL FROM push_tokens WHERE token = $1`, &live, token)
	return owner, live, true
}

// A phone is handed on: the token it registered for A is registered again for B.
// A's sign-out reaches the server late, after that. It must not switch off the
// phone B is now holding, and it must not touch A's other devices.
func TestRevokePushTokenOnlyForCurrentOwner(t *testing.T) {
	h := newHarness(t)
	a, _ := h.signUp("+306900000501", "Α")
	b, _ := h.signUp("+306900000502", "Β")
	aID, bID := h.userID("+306900000501"), h.userID("+306900000502")

	const shared = "ExponentPushToken[shared-phone]"
	const aOther = "ExponentPushToken[a-other-phone]"
	h.registerToken(a, shared)
	h.registerToken(a, aOther)
	h.registerToken(b, shared) // the phone is handed to B

	del := func(access string, body any) int {
		return h.do(http.MethodDelete, "/v1/me/push-token", body, access).Code
	}

	// A's late revoke of the token B now holds.
	if code := del(a, map[string]any{"token": shared}); code != http.StatusNoContent {
		t.Fatalf("late revoke by the old owner = %d, want 204", code)
	}
	if owner, live, _ := h.tokenState(shared); owner != bID || !live {
		t.Fatalf("shared token after A's late revoke: owner %s live %v, want B (%s) live", owner, live, bID)
	}
	if owner, live, _ := h.tokenState(aOther); owner != aID || !live {
		t.Fatalf("A's other device after the late revoke: owner %s live %v, want A live", owner, live)
	}

	// B revokes their own: disabled, and A's other device still is not.
	if code := del(b, map[string]any{"token": shared}); code != http.StatusNoContent {
		t.Fatalf("revoke by the current owner = %d, want 204", code)
	}
	if owner, live, _ := h.tokenState(shared); owner != bID || live {
		t.Fatalf("shared token after B revoked: owner %s live %v, want B disabled", owner, live)
	}
	if _, live, _ := h.tokenState(aOther); !live {
		t.Fatal("revoking B's token disabled A's other device")
	}

	// Again: nothing to do, and that is not an error.
	if code := del(b, map[string]any{"token": shared}); code != http.StatusNoContent {
		t.Fatalf("repeated revoke = %d, want 204", code)
	}
	// A token nobody registered.
	if code := del(a, map[string]any{"token": "ExponentPushToken[never-registered]"}); code != http.StatusNoContent {
		t.Fatalf("revoke of an unknown token = %d, want 204", code)
	}
	if _, _, found := h.tokenState("ExponentPushToken[never-registered]"); found {
		t.Fatal("revoking an unknown token created a row")
	}

	// A can still revoke their own remaining device.
	if code := del(a, map[string]any{"token": aOther}); code != http.StatusNoContent {
		t.Fatalf("revoke of A's own device = %d, want 204", code)
	}
	if _, live, _ := h.tokenState(aOther); live {
		t.Fatal("A's own revoke left the token live")
	}

	// Registering again after a revoke brings it back: the next sign-in on that
	// phone must receive notifications.
	h.registerToken(a, aOther)
	if owner, live, _ := h.tokenState(aOther); owner != aID || !live {
		t.Fatalf("token re-registered after revoke: owner %s live %v, want A live", owner, live)
	}
}

func TestRevokePushTokenValidatesInput(t *testing.T) {
	h := newHarness(t)
	a, _ := h.signUp("+306900000503", "Α")

	if rec := h.do(http.MethodDelete, "/v1/me/push-token", map[string]any{"token": "x"}, ""); rec.Code != http.StatusUnauthorized {
		t.Errorf("no token: DELETE = %d, want 401", rec.Code)
	}
	for name, body := range map[string]any{"empty token": map[string]any{"token": ""}, "no token field": map[string]any{}} {
		rec := h.do(http.MethodDelete, "/v1/me/push-token", body, a)
		if rec.Code != http.StatusBadRequest || h.errorCode(rec) != "invalid_request" {
			t.Errorf("%s: DELETE = %d %s, want 400 invalid_request", name, rec.Code, rec.Body.String())
		}
	}
}
