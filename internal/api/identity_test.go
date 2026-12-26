package api_test

import (
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"carpool/internal/api"
	"carpool/internal/auth"
	"carpool/internal/invites"
)

// identityHarness wires Google/Apple sign-in with the mock verifier, which
// accepts "mock:<subject>".
func identityHarness(t *testing.T, inviteOnly bool) *harness {
	t.Helper()
	v, err := auth.NewFakeIdentityVerifier(true)
	if err != nil {
		t.Fatal(err)
	}
	return newHarnessDeps(t, false, nil, func(d *api.Deps) {
		d.Identity = auth.NewIdentityService(d.Pool, d.Clock)
		d.IdentityVerifier = v
		d.Invites = invites.NewService(d.Pool, d.Clock, inviteOnly)
	})
}

type identityBody struct {
	AccessToken string `json:"access_token"`
	SignupToken string `json:"signup_token"`
}

func (h *harness) identitySignIn(t *testing.T, subject string) identityBody {
	t.Helper()
	rec := h.do(http.MethodPost, "/v1/auth/identity/google", map[string]any{"identity_token": "mock:" + subject}, "")
	if rec.Code != http.StatusOK {
		t.Fatalf("identity sign-in: %d %s", rec.Code, rec.Body.String())
	}
	var b identityBody
	h.decode(rec, &b)
	return b
}

func (h *harness) identityComplete(ticket, code string) *httptest.ResponseRecorder {
	body := map[string]any{"signup_token": ticket, "name": "Νίκη", "home_place_id": feres, "date_of_birth": "1990-01-01"}
	if code != "" {
		body["invite_code"] = code
	}
	return h.do(http.MethodPost, "/v1/auth/identity/signup/complete", body, "")
}

func (h *harness) identitySignUp(t *testing.T, subject string) string {
	t.Helper()
	rec := h.identityComplete(h.identitySignIn(t, subject).SignupToken, "")
	if rec.Code != http.StatusOK {
		t.Fatalf("identity signup: %d %s", rec.Code, rec.Body.String())
	}
	var b identityBody
	h.decode(rec, &b)
	return b.AccessToken
}

func (h *harness) seedInvite(code string, uses int) {
	h.mustExec(`INSERT INTO users (id, phone, name, home_region_id, date_of_birth)
		VALUES (gen_random_uuid(), '+306900000099', 'Μέλος', $1, '1990-01-01') ON CONFLICT (phone) DO NOTHING`, h.regionID)
	h.mustExec(`INSERT INTO invite_codes (code, created_by, max_uses)
		SELECT $1, id, $2 FROM users WHERE phone = '+306900000099'`, code, uses)
}

func (h *harness) count(t *testing.T, sql string) int {
	t.Helper()
	var n int
	h.mustQuery(sql, &n)
	return n
}

func TestIdentitySignupCannotSkipTheInvite(t *testing.T) {
	h := identityHarness(t, true)
	h.seedInvite("GOODCODE", 1)
	ticket := h.identitySignIn(t, "a").SignupToken

	for code, want := range map[string]string{"": "invite_required", "WRONG": "invite_invalid"} {
		rec := h.identityComplete(ticket, code)
		if rec.Code != http.StatusForbidden || h.errorCode(rec) != want {
			t.Fatalf("code %q: %d %s", code, rec.Code, rec.Body.String())
		}
	}
	if n := h.count(t, `SELECT count(*) FROM user_identities`); n != 0 {
		t.Fatalf("a refused signup left %d identities", n)
	}
	if rec := h.identityComplete(ticket, "goodcode"); rec.Code != http.StatusOK {
		t.Fatalf("good code: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.identityComplete(ticket, "GOODCODE"); rec.Code != http.StatusUnauthorized {
		t.Fatalf("ticket used twice: %d %s", rec.Code, rec.Body.String())
	}
	if used, red := h.count(t, `SELECT used_count FROM invite_codes`), h.count(t, `SELECT count(*) FROM invite_redemptions`); used != 1 || red != 1 {
		t.Fatalf("used_count = %d, redemptions = %d, want 1 and 1", used, red)
	}
}

func TestTheLastInviteUseAdmitsOneOfTwoIdentities(t *testing.T) {
	h := identityHarness(t, true)
	h.seedInvite("LASTCODE", 1)
	tickets := []string{h.identitySignIn(t, "a").SignupToken, h.identitySignIn(t, "b").SignupToken}

	codes := make([]int, len(tickets))
	var wg sync.WaitGroup
	for i, ticket := range tickets {
		wg.Go(func() { codes[i] = h.identityComplete(ticket, "LASTCODE").Code })
	}
	wg.Wait()

	if codes[0]+codes[1] != http.StatusOK+http.StatusForbidden {
		t.Fatalf("statuses = %v, want one 200 and one 403", codes)
	}
	if n := h.count(t, `SELECT count(*) FROM user_identities`); n != 1 {
		t.Fatalf("%d accounts, want 1", n)
	}
}

func TestIdentityAccountKeepsNoEmailAndHasNoPhone(t *testing.T) {
	h := identityHarness(t, false)
	access := h.identitySignUp(t, "a")

	if n := h.count(t, `SELECT count(*) FROM information_schema.columns
		WHERE table_name IN ('users','user_identities','identity_signup_tickets') AND column_name ILIKE '%mail%'`); n != 0 {
		t.Fatalf("%d email columns", n)
	}
	var me map[string]any
	h.decode(h.do(http.MethodGet, "/v1/me", nil, access), &me)
	if me["phone"] != "" || me["contact_phone"] != nil {
		t.Fatalf("me phone = %v, contact = %v", me["phone"], me["contact_phone"])
	}
	// Signing in again is the same account, not a second ticket.
	if b := h.identitySignIn(t, "a"); b.AccessToken == "" || b.SignupToken != "" {
		t.Fatalf("second sign-in = %+v", b)
	}
	if rec := h.do(http.MethodPatch, "/v1/me", map[string]any{"name": "Άλλη"}, access); rec.Code != http.StatusOK {
		t.Fatalf("patch me: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.do(http.MethodGet, "/v1/me/export", nil, access); rec.Code != http.StatusOK {
		t.Fatalf("export: %d %s", rec.Code, rec.Body.String())
	}
}

func TestContactPhoneIsValidatedStoredAndRemoved(t *testing.T) {
	h := identityHarness(t, false)
	access := h.identitySignUp(t, "a")
	put := func(phone any) int {
		return h.do(http.MethodPut, "/v1/me/contact-phone", map[string]any{"phone": phone}, access).Code
	}
	for _, bad := range []string{"", "6900000000", "+30 690 000 0000", "+999000000000001", "+3069000000000000000"} {
		if got := put(bad); got != http.StatusBadRequest {
			t.Errorf("%q: %d, want 400", bad, got)
		}
	}
	contact := func() any {
		var me map[string]any
		h.decode(h.do(http.MethodGet, "/v1/me", nil, access), &me)
		return me["contact_phone"]
	}
	if put("+306911111111") != http.StatusNoContent || contact() != "+306911111111" {
		t.Fatalf("contact = %v", contact())
	}
	if put(nil) != http.StatusNoContent || contact() != nil {
		t.Fatalf("after removal contact = %v", contact())
	}
}

// The contact phone wins over the login phone, and an account with neither is
// a trip that still loads, with no phone on it.
func TestTripPhoneForAccountsWithoutALoginPhone(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occ := h.bookedTrip(t)
	h.leavesIn(time.Hour)

	if rec := h.do(http.MethodPut, "/v1/me/contact-phone", map[string]any{"phone": "+306911111111"}, passenger); rec.Code != http.StatusNoContent {
		t.Fatalf("contact phone: %d", rec.Code)
	}
	if got := passengerNamed(t, h.phoneView(t, occ.String(), driver), "Επιβάτης")["phone"]; got != "+306911111111" {
		t.Errorf("driver sees %v, want the contact phone", got)
	}
	h.mustExec(`UPDATE users SET phone = NULL`)
	if got := passengerNamed(t, h.phoneView(t, occ.String(), driver), "Επιβάτης")["phone"]; got != "+306911111111" {
		t.Errorf("driver sees %v, want the contact phone", got)
	}
	if _, ok := h.phoneView(t, occ.String(), passenger).Driver["phone"]; ok {
		t.Error("a driver with no number at all has a phone key")
	}
	h.mustExec(`UPDATE users SET contact_phone = NULL`)
	if _, ok := passengerNamed(t, h.phoneView(t, occ.String(), driver), "Επιβάτης")["phone"]; ok {
		t.Error("a passenger with no number at all has a phone key")
	}
}

func TestPhoneChangeAndSMSDeletionRefuseAnAccountWithNoPhone(t *testing.T) {
	h := identityHarness(t, false)
	access := h.identitySignUp(t, "a")

	rec := h.do(http.MethodPost, "/v1/me/phone/request", map[string]any{"phone": "+306911111111"}, access)
	if rec.Code != http.StatusConflict || h.errorCode(rec) != "no_login_phone" {
		t.Errorf("phone change: %d %s", rec.Code, rec.Body.String())
	}
	rec = h.do(http.MethodPost, "/v1/me/delete-code", nil, access)
	if rec.Code != http.StatusConflict || h.errorCode(rec) != "identity_required" {
		t.Errorf("delete code: %d %s", rec.Code, rec.Body.String())
	}
}

func TestAnIdentityAccountDeletesItselfWithAFreshToken(t *testing.T) {
	h := identityHarness(t, false)
	h.identitySignUp(t, "other")
	access := h.identitySignUp(t, "a")
	del := func(token, subject string) *httptest.ResponseRecorder {
		return h.do(http.MethodDelete, "/v1/me", map[string]any{"provider": "google", "identity_token": "mock:" + subject}, token)
	}
	if rec := del(access, "other"); rec.Code != http.StatusForbidden {
		t.Fatalf("somebody else's identity: %d %s", rec.Code, rec.Body.String())
	}
	if rec := del(access, "a"); rec.Code != http.StatusNoContent {
		t.Fatalf("delete: %d %s", rec.Code, rec.Body.String())
	}
	if n := h.count(t, `SELECT count(*) FROM user_identities`); n != 1 {
		t.Fatalf("identities left = %d, want the other one", n)
	}
	if b := h.identitySignIn(t, "a"); b.SignupToken == "" {
		t.Fatal("a deleted account's identity still signs in")
	}
}

func TestAnOldAccountLinksAnIdentityOnce(t *testing.T) {
	h := identityHarness(t, false)
	old, _ := h.signUp("+306900000001", "Παλιός")
	other, _ := h.signUp("+306900000002", "Άλλος")
	link := func(token, subject string) int {
		return h.do(http.MethodPost, "/v1/me/identities/google", map[string]any{"identity_token": "mock:" + subject}, token).Code
	}
	if got := link(old, "a"); got != http.StatusNoContent {
		t.Fatalf("link: %d", got)
	}
	if got := link(old, "a"); got != http.StatusNoContent {
		t.Errorf("linking again: %d", got)
	}
	if got := link(other, "a"); got != http.StatusConflict {
		t.Errorf("second account takes the identity: %d, want 409", got)
	}
	if got := link(old, "b"); got != http.StatusConflict {
		t.Errorf("second google identity on one account: %d, want 409", got)
	}
	// A token the provider refuses must not look like a dead session.
	if rec := h.do(http.MethodPost, "/v1/me/identities/google", map[string]any{"identity_token": "forged"}, old); rec.Code != http.StatusForbidden || h.errorCode(rec) != "invalid_identity" {
		t.Errorf("forged: %d %s", rec.Code, rec.Body.String())
	}
	var me, viaGoogle map[string]any
	h.decode(h.do(http.MethodGet, "/v1/me", nil, old), &me)
	h.decode(h.do(http.MethodGet, "/v1/me", nil, h.identitySignIn(t, "a").AccessToken), &viaGoogle)
	if me["id"] != viaGoogle["id"] {
		t.Fatalf("google signs into %v, want %v", viaGoogle["id"], me["id"])
	}
}

// A ticket issued before the identity was linked elsewhere must not 500.
func TestASignupWhoseIdentityWasTakenMeanwhileIsAConflict(t *testing.T) {
	h := identityHarness(t, false)
	old, _ := h.signUp("+306900000001", "Παλιός")
	ticket := h.identitySignIn(t, "a").SignupToken
	h.do(http.MethodPost, "/v1/me/identities/google", map[string]any{"identity_token": "mock:a"}, old)
	if rec := h.identityComplete(ticket, ""); rec.Code != http.StatusConflict {
		t.Fatalf("status = %d %s", rec.Code, rec.Body.String())
	}
}

func TestClosedOTPSignupStillSignsInOldAccounts(t *testing.T) {
	h := newHarnessDeps(t, false, nil, func(d *api.Deps) { d.OTPSignupClosed = true })
	verify := func() *httptest.ResponseRecorder {
		h.do(http.MethodPost, "/v1/auth/otp/request", map[string]any{"phone": phone}, "")
		return h.do(http.MethodPost, "/v1/auth/otp/verify", map[string]any{"phone": phone, "code": h.sms.LastCode()}, "")
	}
	rec := verify()
	if rec.Code != http.StatusForbidden || h.errorCode(rec) != "signup_closed" {
		t.Fatalf("new number: %d %s", rec.Code, rec.Body.String())
	}
	h.mustExec(`INSERT INTO users (phone, name, home_region_id, date_of_birth) VALUES ($1, 'Παλιός', $2, '1990-01-01')`, phone, h.regionID)
	if rec := verify(); rec.Code != http.StatusOK {
		t.Fatalf("old account: %d %s", rec.Code, rec.Body.String())
	}
}
