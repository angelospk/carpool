package api

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/google/uuid"

	"carpool/internal/privacy"
)

func (d Deps) privacyError(w http.ResponseWriter, err error) bool {
	switch {
	case err == nil:
		return false
	case errors.Is(err, privacy.ErrAlliesNeedsAlly):
		writeError(w, http.StatusBadRequest, "allies_only_needs_ally", "say you are an ally first")
	case errors.Is(err, privacy.ErrLayer):
		writeError(w, http.StatusBadRequest, "invalid_layer", "a layer is 1 to 4")
	case errors.Is(err, privacy.ErrPref):
		writeError(w, http.StatusBadRequest, "invalid_preference", "that is not a preference this app knows")
	case errors.Is(err, privacy.ErrNotMet), errors.Is(err, privacy.ErrNoRide):
		writeError(w, http.StatusNotFound, "not_found", "no such thing")
	default:
		slog.Error("privacy", "error", err)
		writeError(w, http.StatusInternalServerError, "internal", "could not do that")
	}
	return true
}

func (d Deps) handlePrivacy(w http.ResponseWriter, r *http.Request) {
	userID, _ := callerID(r.Context())
	s, err := privacy.Get(r.Context(), d.Pool, userID)
	if d.privacyError(w, err) {
		return
	}
	writeJSON(w, http.StatusOK, s)
}

func (d Deps) handleSetPrivacy(w http.ResponseWriter, r *http.Request) {
	userID, _ := callerID(r.Context())
	var body privacy.Change
	if !decodeJSON(w, r, &body) {
		return
	}
	s, err := privacy.Set(r.Context(), d.Pool, userID, body)
	if d.privacyError(w, err) {
		return
	}
	writeJSON(w, http.StatusOK, s)
}

func (d Deps) handleFavorites(w http.ResponseWriter, r *http.Request) {
	userID, _ := callerID(r.Context())
	out, err := privacy.Favorites(r.Context(), d.Pool, userID)
	if d.privacyError(w, err) {
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"favorites": append([]privacy.Favorite{}, out...)})
}

func (d Deps) handleSetFavorite(w http.ResponseWriter, r *http.Request) {
	userID, _ := callerID(r.Context())
	other, err := uuid.Parse(chiURLParam(r, "id"))
	if err != nil {
		writeError(w, http.StatusNotFound, "not_found", "no such person")
		return
	}
	if r.Method == http.MethodDelete {
		err = privacy.RemoveFavorite(r.Context(), d.Pool, userID, other)
	} else {
		err = privacy.AddFavorite(r.Context(), d.Pool, userID, other)
	}
	if d.privacyError(w, err) {
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleTravel(w http.ResponseWriter, r *http.Request) {
	userID, _ := callerID(r.Context())
	out, err := privacy.Travel(r.Context(), d.Pool, userID)
	if d.privacyError(w, err) {
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"prefs": append([]privacy.TravelPref{}, out...)})
}

func (d Deps) handleSetTravel(w http.ResponseWriter, r *http.Request) {
	userID, _ := callerID(r.Context())
	var body struct {
		Prefs []privacy.TravelPref `json:"prefs"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	if d.privacyError(w, privacy.SetTravel(r.Context(), d.Pool, userID, body.Prefs)) {
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// handleAnnounce previews (GET) or sends (POST) "who should know" for one of
// the caller's routes or searches.
func (d Deps) handleAnnounce(route bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		userID, _ := callerID(r.Context())
		id, err := uuid.Parse(chiURLParam(r, "id"))
		if err != nil {
			writeError(w, http.StatusNotFound, "not_found", "no such ride")
			return
		}
		ride := privacy.Ride{ID: id, Route: route}
		if r.Method == http.MethodGet {
			a, err := privacy.Preview(r.Context(), d.Pool, userID, ride, d.now(), d.Location)
			if d.privacyError(w, err) {
				return
			}
			writeJSON(w, http.StatusOK, a)
			return
		}
		var body struct {
			Favorites bool        `json:"favorites"`
			GroupIDs  []uuid.UUID `json:"group_ids"`
		}
		if !decodeJSON(w, r, &body) {
			return
		}
		if d.privacyError(w, privacy.Announce(r.Context(), d.Pool, userID, ride,
			body.Favorites, body.GroupIDs, d.now(), d.Location)) {
			return
		}
		// No count of who got it: it would say who is filtering the sender out.
		w.WriteHeader(http.StatusNoContent)
	}
}
