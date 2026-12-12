package api

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/jackc/pgx/v5"

	"carpool/internal/account"
	"carpool/internal/auth"
)

// handleMyInvite returns the caller's own invite code, minting one the first
// time they ask.
func (d Deps) handleMyInvite(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}

	code, err := d.Invites.Mine(r.Context(), userID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not load your invite")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"code": code.Code, "max_uses": code.MaxUses, "used_count": code.UsedCount,
	})
}

// handleExportMe returns everything held about the caller, as a JSON download.
func (d Deps) handleExportMe(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}

	body, err := d.Account.Export(r.Context(), userID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not build your export")
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Content-Disposition", `attachment; filename="carpool-data.json"`)
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(body)
}

// handleRequestDeleteCode texts the caller the code that DELETE /me demands.
func (d Deps) handleRequestDeleteCode(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}

	code, err := d.DeleteCode.Request(r.Context(), userID)
	switch {
	case errors.Is(err, auth.ErrTooManyDeleteCodes):
		writeError(w, http.StatusTooManyRequests, "rate_limited", "too many attempts; try again later")
		return
	case errors.Is(err, auth.ErrDeleteCodeFailed):
		writeError(w, http.StatusNotFound, "not_found", "no such account")
		return
	case err != nil:
		writeError(w, http.StatusInternalServerError, "internal", "the code could not be sent")
		return
	}

	if d.DevMode && !d.DevOTPLogOnly {
		// Same rule as sign-in: the code comes back only where the log already
		// prints it.
		writeJSON(w, http.StatusOK, map[string]any{"dev_code": code})
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// handleDeleteMe erases the caller, once they have shown a fresh SMS code.
func (d Deps) handleDeleteMe(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}

	// An access token alone is not enough to erase an account (QA 2026-10-17
	// A14). An absent body is "no code", not a malformed request.
	var body struct {
		Code string `json:"code"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBodyBytes))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&body); err != nil && !errors.Is(err, io.EOF) {
		writeError(w, http.StatusBadRequest, "invalid_request", "the request body is not valid JSON")
		return
	}
	if body.Code == "" {
		writeError(w, http.StatusBadRequest, "code_required", "a code sent to your phone is required")
		return
	}
	// The code is spent in the same transaction as the erasure, so an erasure
	// that fails leaves the code usable.
	err := d.DeleteCode.SpendThen(r.Context(), userID, body.Code,
		func(ctx context.Context, tx pgx.Tx) error { return d.Account.DeleteIn(ctx, tx, userID) })
	switch {
	case errors.Is(err, auth.ErrDeleteCodeFailed):
		writeError(w, http.StatusForbidden, "bad_code", "that code is not valid or has expired")
		return
	case errors.Is(err, account.ErrNotFound):
		writeError(w, http.StatusNotFound, "not_found", "no such account")
		return
	case err != nil:
		writeError(w, http.StatusInternalServerError, "internal", "could not delete your account")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
