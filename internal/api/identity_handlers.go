package api

import (
	"errors"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/auth"
	"carpool/internal/domain"
	"carpool/internal/places"
	"carpool/internal/store"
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

func (d Deps) handleIdentitySignIn(w http.ResponseWriter, r *http.Request) {
	if d.Identity == nil || d.IdentityVerifier == nil {
		writeError(w, http.StatusNotFound, "not_found", "identity sign-in is unavailable")
		return
	}
	provider, ok := identityProvider(chiURLParam(r, "provider"))
	if !ok {
		writeError(w, http.StatusBadRequest, "invalid_provider", "provider must be google or apple")
		return
	}
	var body struct {
		IdentityToken string `json:"identity_token"`
	}
	if !decodeJSON(w, r, &body) || strings.TrimSpace(body.IdentityToken) == "" {
		if body.IdentityToken == "" {
			writeError(w, http.StatusBadRequest, "invalid_request", "identity_token is required")
		}
		return
	}
	claims, err := d.IdentityVerifier.Verify(r.Context(), provider, body.IdentityToken)
	if err != nil {
		writeError(w, http.StatusUnauthorized, "invalid_identity", "the identity token is not valid")
		return
	}
	result, err := d.Identity.SignIn(r.Context(), claims)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not sign in")
		return
	}
	if result.SignupToken != "" {
		writeJSON(w, http.StatusOK, map[string]any{"signup_token": result.SignupToken, "expires_at": result.ExpiresAt})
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
	if d.Identity == nil {
		writeError(w, http.StatusNotFound, "not_found", "identity sign-in is unavailable")
		return
	}
	var body struct{ SignupToken, Name, HomePlaceID, DateOfBirth string }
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
	id, err := d.Identity.Complete(r.Context(), body.SignupToken, name, region.ID, born)
	if errors.Is(err, auth.ErrIdentityTicket) {
		writeError(w, http.StatusUnauthorized, "invalid_token", "that signup has expired; start again")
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
	if d.Identity == nil || d.IdentityVerifier == nil {
		writeError(w, http.StatusNotFound, "not_found", "identity sign-in is unavailable")
		return
	}
	id, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	provider, ok := identityProvider(chiURLParam(r, "provider"))
	if !ok {
		writeError(w, http.StatusBadRequest, "invalid_provider", "provider must be google or apple")
		return
	}
	var body struct {
		IdentityToken string `json:"identity_token"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	claims, err := d.IdentityVerifier.Verify(r.Context(), provider, body.IdentityToken)
	if err != nil {
		writeError(w, http.StatusUnauthorized, "invalid_identity", "the identity token is not valid")
		return
	}
	if err = d.Identity.Link(r.Context(), id, claims); errors.Is(err, auth.ErrIdentityConflict) {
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
		phone = strings.TrimSpace(*body.Phone)
	}
	if len(phone) > 32 {
		writeError(w, http.StatusBadRequest, "invalid_phone", "contact phone is too long")
		return
	}
	if _, err := d.Pool.Exec(r.Context(), `UPDATE users SET contact_phone=NULLIF($2,''), updated_at=now() WHERE id=$1`, id, phone); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save contact phone")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
func (d Deps) handleContactAgreement(w http.ResponseWriter, r *http.Request) {
	me, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	other, err := uuid.Parse(chiURLParam(r, "id"))
	if err != nil || other == me {
		writeError(w, http.StatusBadRequest, "invalid_user", "that user is not valid")
		return
	}
	var body struct {
		Status string `json:"status"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	status := strings.ToLower(body.Status)
	if status != "pending" && status != "accepted" && status != "declined" {
		writeError(w, http.StatusBadRequest, "invalid_status", "status must be pending, accepted or declined")
		return
	}
	// The pair is stored with the contact owner first. Only the owner may
	// accept or decline an existing request. This prevents a requester from
	// granting themselves access by posting `accepted`.
	var owner, requester uuid.UUID
	if status == "pending" {
		owner, requester = other, me
	} else {
		owner, requester = me, other
		var pending bool
		if err = d.Pool.QueryRow(r.Context(), `SELECT EXISTS (SELECT 1 FROM contact_agreements WHERE owner_id=$1 AND requester_id=$2 AND status='pending')`, owner, requester).Scan(&pending); err != nil {
			writeError(w, http.StatusInternalServerError, "internal", "could not check contact agreement")
			return
		}
		if !pending {
			writeError(w, http.StatusForbidden, "agreement_required", "there is no pending contact request")
			return
		}
	}
	if _, err = d.Pool.Exec(r.Context(), `INSERT INTO contact_agreements(owner_id,requester_id,status) VALUES($1,$2,$3) ON CONFLICT(owner_id,requester_id) DO UPDATE SET status=excluded.status,updated_at=now()`, owner, requester, status); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save contact agreement")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
func (d Deps) handleGetContact(w http.ResponseWriter, r *http.Request) {
	me, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	other, err := uuid.Parse(chiURLParam(r, "id"))
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_user", "that user is not valid")
		return
	}
	var phone *string
	err = d.Pool.QueryRow(r.Context(), `SELECT u.contact_phone FROM users u WHERE u.id=$1 AND EXISTS (SELECT 1 FROM contact_agreements a WHERE ((a.owner_id=$1 AND a.requester_id=$2) OR (a.owner_id=$2 AND a.requester_id=$1)) AND a.status='accepted')`, other, me).Scan(&phone)
	if errors.Is(err, pgx.ErrNoRows) {
		writeError(w, http.StatusNotFound, "not_found", "user not found")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not load contact")
		return
	}
	if phone == nil {
		writeJSON(w, http.StatusOK, map[string]any{"phone": nil})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"phone": *phone})
}
