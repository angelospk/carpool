package api

import (
	"net/http"

	"github.com/google/uuid"

	"carpool/internal/domain"
	"carpool/internal/geo"
)

// handleProposePoint is «Ναι, αλλά…»: the driver names another place to meet.
func (d Deps) handleProposePoint(w http.ResponseWriter, r *http.Request) {
	userID, askID, ok := d.askRouteParams(w, r)
	if !ok {
		return
	}
	var body struct {
		Lon   float64 `json:"lon"`
		Lat   float64 `json:"lat"`
		Label string  `json:"label"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	label, err := domain.NormalisePlaceLabel(body.Label)
	if err != nil || label == "" {
		writeError(w, http.StatusBadRequest, "invalid_label", "name the meeting point")
		return
	}
	point := geo.Point{Lon: body.Lon, Lat: body.Lat}
	if err := d.Asks.Propose(r.Context(), askID, userID, point, label); err != nil {
		status, code, message := askErrorStatus(err)
		writeError(w, status, code, message)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// handleAcceptPoint is the passenger saying yes to the proposed point.
func (d Deps) handleAcceptPoint(w http.ResponseWriter, r *http.Request) {
	userID, requestID, ok := d.askRouteParams(w, r)
	if !ok {
		return
	}
	var body struct {
		ProposalID uuid.UUID `json:"proposal_id"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	bookingID, err := d.Asks.AcceptProposal(r.Context(), requestID, userID, body.ProposalID)
	if err != nil {
		status, code, message := askErrorStatus(err)
		writeError(w, status, code, message)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"booking_id": bookingID})
}

// handleRejectPoint is the passenger saying no to the proposed point.
func (d Deps) handleRejectPoint(w http.ResponseWriter, r *http.Request) {
	userID, requestID, ok := d.askRouteParams(w, r)
	if !ok {
		return
	}
	if err := d.Asks.RejectProposal(r.Context(), requestID, userID); err != nil {
		status, code, message := askErrorStatus(err)
		writeError(w, status, code, message)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
