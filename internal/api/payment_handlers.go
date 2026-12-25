package api

import (
	"net/http"
	"regexp"
	"strings"
)

// How a driver is paid: a Revolut name and the mobile IRIS is registered to.
// The app shows them to that driver's passengers at the end of a ride and does
// not check that anything was paid.

var (
	revolutTag = regexp.MustCompile(`^[a-z0-9]{3,16}$`)
	irisMobile = regexp.MustCompile(`^69[0-9]{8}$`)
)

func (d Deps) handleGetPayment(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var revolut, iris *string
	if err := d.Pool.QueryRow(r.Context(), `SELECT revolut_tag, iris_phone FROM users WHERE id = $1`,
		userID).Scan(&revolut, &iris); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read how you are paid")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"revolut_tag": revolut, "iris_phone": iris})
}

// handlePutPayment replaces both; an empty or absent one is taken away.
func (d Deps) handlePutPayment(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var body struct {
		RevolutTag string `json:"revolut_tag"`
		IrisPhone  string `json:"iris_phone"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	revolut := strings.ToLower(strings.TrimPrefix(strings.TrimSpace(body.RevolutTag), "@"))
	iris := strings.TrimPrefix(strings.ReplaceAll(body.IrisPhone, " ", ""), "+30")
	if revolut != "" && !revolutTag.MatchString(revolut) {
		writeError(w, http.StatusBadRequest, "invalid_revolut", "that is not a Revolut name")
		return
	}
	if iris != "" && !irisMobile.MatchString(iris) {
		writeError(w, http.StatusBadRequest, "invalid_iris", "IRIS takes a Greek mobile number")
		return
	}
	if _, err := d.Pool.Exec(r.Context(), `
		UPDATE users SET revolut_tag = NULLIF($2, ''), iris_phone = NULLIF($3, ''), updated_at = now()
		 WHERE id = $1`, userID, revolut, iris); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save how you are paid")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
