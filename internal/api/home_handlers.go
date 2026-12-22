package api

import (
	"log/slog"
	"net/http"

	"carpool/internal/store"
)

// handleHome is the whole home screen in one answer: the next trip, what is
// waiting on the user, and the request they are waiting on, all read from one
// snapshot (store.LoadHome).
//
// A part that cannot be read fails the whole answer with a 500. Leaving it out
// would show "nothing planned" to somebody who has a ride in the morning, and
// the app keeps what it showed last on an error, which it cannot do for a
// success.
//
// Nothing here asks the router: the home must work with OSRM down.
func (d Deps) handleHome(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}

	home, err := store.LoadHome(r.Context(), d.Pool, userID, d.now())
	if err != nil {
		slog.Error("reading the home", "error", err)
		writeError(w, http.StatusInternalServerError, "internal", "could not load the home screen")
		return
	}

	actions := make([]map[string]any, 0, len(home.PendingActions))
	for _, a := range home.PendingActions {
		actions = append(actions, map[string]any{
			"type":           "answer_ask",
			"ask_id":         a.ID,
			"occurrence_id":  a.OccurrenceID,
			"passenger_name": a.PassengerName,
			"seats":          a.Seats,
			"expires_at":     d.inZone(a.ExpiresAt),
		})
	}

	var openRequest map[string]any
	if home.OpenRequest != nil {
		openRequest = d.requestStatusJSON(*home.OpenRequest)
	}

	recent := make([]map[string]any, 0, len(home.RecentRoutes))
	for _, rr := range home.RecentRoutes {
		recent = append(recent, map[string]any{
			"booking_id":        rr.BookingID,
			"origin_label":      rr.OriginLabel,
			"destination_label": rr.DestinationLabel,
			"origin_lon":        rr.OriginLon,
			"origin_lat":        rr.OriginLat,
			"destination_lon":   rr.DestLon,
			"destination_lat":   rr.DestLat,
			"driver_name":       rr.DriverName,
			"last_depart":       d.inZone(rr.LastDepart),
		})
	}

	w.Header().Set("Cache-Control", "private, no-store")
	writeJSON(w, http.StatusOK, map[string]any{
		"server_time":     d.inZone(home.ServerTime),
		"user":            map[string]any{"id": home.User.ID, "name": home.User.Name},
		"next_trip":       d.homeTripJSON(home.NextTrip),
		"pending_actions": actions,
		"open_request":    openRequest,
		"recent_routes":   recent,
	})
}

// homeTripJSON is the next-trip card of the contract. A nil trip is an explicit
// null.
func (d Deps) homeTripJSON(t *store.HomeTrip) map[string]any {
	if t == nil {
		return nil
	}
	pickupAt := any(nil)
	if t.PickupAt != nil {
		pickupAt = d.inZone(*t.PickupAt)
	}
	return map[string]any{
		"id":                t.OccurrenceID,
		"role":              t.Role,
		"status":            t.Status,
		"request_id":        t.RequestID,
		"booking_id":        t.BookingID,
		"depart_earliest":   d.inZone(t.DepartEarliest),
		"depart_latest":     d.inZone(t.DepartLatest),
		"pickup_at":         pickupAt,
		"pickup_label":      t.PickupLabel,
		"destination_label": t.DestinationLabel,
		"driver_name":       t.DriverName,
		"car_model":         t.CarModel,
		"car_color":         t.CarColor,
		"seats":             t.Seats,
		"seats_free":        t.SeatsFree,
		"passenger_count":   t.PassengerCount,
		"price_eur":         t.PriceEUR,
		"confirmed_by_me":   t.ConfirmedByMe,
	}
}
