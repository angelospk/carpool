package api

import (
	"errors"
	"net/http"

	"github.com/google/uuid"

	"carpool/internal/asks"
	"carpool/internal/bookings"
	"carpool/internal/store"
)

// callerAndID reads the caller and the id in the path.
func (d Deps) callerAndID(w http.ResponseWriter, r *http.Request) (uuid.UUID, uuid.UUID, bool) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return uuid.Nil, uuid.Nil, false
	}
	id, err := uuid.Parse(chiURLParam(r, "id"))
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_request", "the id must be a uuid")
		return uuid.Nil, uuid.Nil, false
	}
	return userID, id, true
}

// handleCancelBooking gives back one seat.
func (d Deps) handleCancelBooking(w http.ResponseWriter, r *http.Request) {
	userID, bookingID, ok := d.callerAndID(w, r)
	if !ok {
		return
	}
	switch err := d.Bookings.Cancel(r.Context(), bookingID, userID); {
	// Somebody else's seat answers as a missing one, so an id cannot be probed.
	case errors.Is(err, bookings.ErrNotFound), errors.Is(err, bookings.ErrNotYours):
		writeError(w, http.StatusNotFound, "not_found", "no such booking")
		return
	case errors.Is(err, bookings.ErrDeparted):
		writeError(w, http.StatusConflict, "departed", "that trip has already left")
		return
	case err != nil:
		writeError(w, http.StatusInternalServerError, "internal", "could not cancel that seat")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// handlePastTrips lists the rides the caller has already taken, which is where
// «Ξανά» starts from.
func (d Deps) handlePastTrips(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}

	trips, err := store.PastTrips(r.Context(), d.Pool, userID, d.now(), 20)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not load your rides")
		return
	}
	out := make([]map[string]any, 0, len(trips))
	for _, t := range trips {
		out = append(out, map[string]any{
			"id":                t.OccurrenceID,
			"booking_id":        t.BookingID,
			"role":              "passenger",
			"depart_earliest":   t.DepartEarliest,
			"depart_latest":     t.DepartLatest,
			"status":            t.Status,
			"route_km":          t.RouteKm,
			"origin_label":      t.OriginLabel,
			"destination_label": t.DestLabel,
			"price_eur":         t.PriceEUR,
			"seats_free":        t.SeatsFree,
			"seats":             t.Seats,
			"driver_name":       t.DriverName,
			"origin_lon":        t.OriginLon,
			"origin_lat":        t.OriginLat,
			"destination_lon":   t.DestLon,
			"destination_lat":   t.DestLat,
			"confirmed_by_me":   t.ConfirmedByMe,
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{"trips": out})
}

// handleAgain asks the same driver for the same ride, on their next running.
func (d Deps) handleAgain(w http.ResponseWriter, r *http.Request) {
	userID, bookingID, ok := d.callerAndID(w, r)
	if !ok {
		return
	}

	requestID, askID, err := d.Asks.Again(r.Context(), bookingID, userID)
	switch {
	// Somebody else's booking answers as a missing one, so an id cannot be
	// probed.
	case errors.Is(err, asks.ErrNothingToRepeat), errors.Is(err, asks.ErrNotYours):
		writeError(w, http.StatusConflict, "nothing_to_repeat",
			"that route has no next trip with a free seat")
		return
	case errors.Is(err, asks.ErrNoCandidates):
		// The request stands; that particular day simply did not work out.
		writeJSON(w, http.StatusOK, map[string]any{"request_id": requestID, "asking": false})
		return
	case err != nil:
		writeError(w, http.StatusInternalServerError, "internal", "could not repeat that ride")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"request_id": requestID, "ask_id": askID, "asking": true,
	})
}
