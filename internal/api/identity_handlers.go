package api

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"carpool/internal/auth"
	"carpool/internal/domain"
	"carpool/internal/invites"
	"carpool/internal/places"
	"carpool/internal/store"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

func identityProvider(name string) (auth.IdentityProvider, bool) {
	switch strings.ToLower(name) {
	case "google":
		return auth.ProviderGoogle, true
	case "apple":
		return auth.ProviderApple, true
	default:
		return "", false
	}
}

// verifyIdentity turns a provider name and token into claims, or answers why not.
func (d Deps) verifyIdentity(w http.ResponseWriter, r *http.Request, name, token string) (auth.IdentityClaims, bool) {
	provider, ok := identityProvider(name)
	switch {
	case d.IdentityVerifier == nil:
		writeError(w, http.StatusNotFound, "not_found", "identity sign-in is unavailable")
	case !ok:
		writeError(w, http.StatusBadRequest, "invalid_provider", "provider must be google or apple")
	case strings.TrimSpace(token) == "":
		writeError(w, http.StatusBadRequest, "invalid_request", "identity_token is required")
	default:
		claims, err := d.IdentityVerifier.Verify(r.Context(), provider, token)
		if err == nil {
			return claims, true
		}
		writeError(w, http.StatusUnauthorized, "invalid_identity", "the identity token is not valid")
	}
	return auth.IdentityClaims{}, false
}

// forbidUnauthorized answers 403 where the handler would answer 401.
type forbidUnauthorized struct{ http.ResponseWriter }

func (f forbidUnauthorized) WriteHeader(status int) {
	if status == http.StatusUnauthorized {
		status = http.StatusForbidden
	}
	f.ResponseWriter.WriteHeader(status)
}

// identityClaims reads {"identity_token"} and verifies it for the path's provider.
func (d Deps) identityClaims(w http.ResponseWriter, r *http.Request) (auth.IdentityClaims, bool) {
	var body struct {
		IdentityToken string `json:"identity_token"`
	}
	if !decodeJSON(w, r, &body) {
		return auth.IdentityClaims{}, false
	}
	return d.verifyIdentity(w, r, chiURLParam(r, "provider"), body.IdentityToken)
}

func (d Deps) handleIdentitySignIn(w http.ResponseWriter, r *http.Request) {
	claims, ok := d.identityClaims(w, r)
	if !ok {
		return
	}
	result, err := d.Identity.SignIn(r.Context(), claims)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not sign in")
		return
	}
	if result.SignupToken != "" {
		writeJSON(w, http.StatusOK, map[string]any{
			"signup_token": result.SignupToken,
			"expires_at":   result.ExpiresAt,
			"display_name": result.DisplayName,
		})
		return
	}
	if result.Status != "active" {
		writeError(w, http.StatusForbidden, "account_suspended", "this account cannot be used")
		return
	}
	pair, err := d.Sessions.Create(r.Context(), result.UserID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not start a session")
		return
	}
	writeJSON(w, http.StatusOK, tokenResponse(pair))
}

func (d Deps) handleIdentitySignup(w http.ResponseWriter, r *http.Request) {
	var body struct {
		SignupToken string `json:"signup_token"`
		Name        string `json:"name"`
		HomePlaceID string `json:"home_place_id"`
		DateOfBirth string `json:"date_of_birth"`
		Invite      string `json:"invite_code"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	if strings.TrimSpace(body.Name) == "" {
		writeError(w, http.StatusBadRequest, "invalid_request", "name is required")
		return
	}
	name, err := domain.NormaliseName(body.Name)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_name", "that name cannot be used")
		return
	}
	today := domain.DateIn(d.Clock.Now(), d.Location)
	born, err := domain.ParseBirthDate(body.DateOfBirth, today)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_birth_date", "your date of birth is needed, as YYYY-MM-DD")
		return
	}
	if !domain.IsAdultOn(born, today) {
		writeError(w, http.StatusForbidden, "underage", "this app is for adults")
		return
	}
	place, ok := places.ByID(body.HomePlaceID)
	if !ok {
		writeError(w, http.StatusBadRequest, "unknown_place", "that is not a settlement we know")
		return
	}
	region, err := store.RegionAt(r.Context(), d.Pool, place.Lon, place.Lat)
	if errors.Is(err, store.ErrOutsideGreece) {
		writeError(w, http.StatusBadRequest, "unknown_place", "that settlement is outside the country")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not locate that town")
		return
	}
	var spend func(context.Context, pgx.Tx, uuid.UUID) error
	if d.Invites != nil && d.Invites.Required() {
		// Identity sign-up has the same invite gate as OTP sign-up. The
		// redemption is spent in the account transaction, after the user row is
		// created, so a failed profile insert never consumes a code.
		spend = func(ctx context.Context, tx pgx.Tx, id uuid.UUID) error {
			return d.Invites.SpendForUserTx(ctx, tx, strings.ToUpper(strings.TrimSpace(body.Invite)), id, d.Clock.Now())
		}
	}
	id, err := d.Identity.Complete(r.Context(), body.SignupToken, name, region.ID, born, spend)
	if errors.Is(err, invites.ErrCodeRequired) {
		writeError(w, http.StatusForbidden, "invite_required", "this pilot is invite-only")
		return
	}
	if errors.Is(err, invites.ErrCodeNotUsable) {
		writeError(w, http.StatusForbidden, "invite_invalid", "that invite code cannot be used")
		return
	}
	if errors.Is(err, auth.ErrIdentityTicket) {
		writeError(w, http.StatusUnauthorized, "invalid_token", "that signup has expired; start again")
		return
	}
	if errors.Is(err, auth.ErrIdentityConflict) {
		writeError(w, http.StatusConflict, "identity_in_use", "that identity is linked to another account")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not create the account")
		return
	}
	pair, err := d.Sessions.Create(r.Context(), id)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not start a session")
		return
	}
	writeJSON(w, http.StatusOK, tokenResponse(pair))
}

func (d Deps) handleIdentityLink(w http.ResponseWriter, r *http.Request) {
	id, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	// 403, not the sign-in's 401: the app reads 401 as a dead session and
	// signs out.
	claims, ok := d.identityClaims(forbidUnauthorized{w}, r)
	if !ok {
		return
	}
	if err := d.Identity.Link(r.Context(), id, claims); errors.Is(err, auth.ErrIdentityConflict) {
		writeError(w, http.StatusConflict, "identity_in_use", "that identity is linked to another account")
		return
	} else if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not link identity")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleSetContactPhone(w http.ResponseWriter, r *http.Request) {
	id, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var body struct {
		Phone *string `json:"phone"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	phone := ""
	if body.Phone != nil {
		var err error
		phone, err = auth.NormalizePhone(*body.Phone)
		if err != nil {
			writeError(w, http.StatusBadRequest, "invalid_phone", "contact phone must use E.164 format")
			return
		}
	}
	if _, err := d.Pool.Exec(r.Context(), `UPDATE users SET contact_phone=NULLIF($2,''), updated_at=now() WHERE id=$1 AND status='active'`, id, phone); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save contact phone")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
