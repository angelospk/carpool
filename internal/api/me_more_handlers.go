package api

import (
	"errors"
	"net/http"

	"github.com/google/uuid"

	"carpool/internal/mysettings"
	"carpool/internal/news"
	"carpool/internal/radar"
	"carpool/internal/rules"
)

func (d Deps) handleNews(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	items, err := news.List(r.Context(), d.Pool, userID, d.now())
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not load the news")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (d Deps) handleWatches(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	watches, err := radar.List(r.Context(), d.Pool, userID, d.now())
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not load the radar")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"watches": watches})
}

func writeRadarError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, radar.ErrInvalid):
		writeError(w, http.StatusBadRequest, "invalid_watch", "that cannot be looked for")
	case errors.Is(err, radar.ErrTooMany):
		writeError(w, http.StatusConflict, "too_many_watches", "switch one off or remove it first")
	case errors.Is(err, radar.ErrNotFound):
		writeError(w, http.StatusNotFound, "not_found", "no such watch")
	default:
		writeError(w, http.StatusInternalServerError, "internal", "could not save the radar")
	}
}

func (d Deps) handleCreateWatch(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var body radar.Watch
	if !decodeJSON(w, r, &body) {
		return
	}
	id, err := radar.Create(r.Context(), d.Pool, userID, body)
	if err != nil {
		writeRadarError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"id": id})
}

// watchIdentity is the caller and the watch named in the path.
func watchIdentity(w http.ResponseWriter, r *http.Request) (userID, id uuid.UUID, ok bool) {
	userID, ok = callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return userID, id, false
	}
	id, err := uuid.Parse(chiURLParam(r, "id"))
	if err != nil {
		writeError(w, http.StatusNotFound, "not_found", "no such watch")
		return userID, id, false
	}
	return userID, id, true
}

func (d Deps) handleSetWatch(w http.ResponseWriter, r *http.Request) {
	userID, id, ok := watchIdentity(w, r)
	if !ok {
		return
	}
	var body struct {
		Active bool `json:"active"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	if err := radar.SetActive(r.Context(), d.Pool, userID, id, body.Active); err != nil {
		writeRadarError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleDeleteWatch(w http.ResponseWriter, r *http.Request) {
	userID, id, ok := watchIdentity(w, r)
	if !ok {
		return
	}
	if err := radar.Delete(r.Context(), d.Pool, userID, id); err != nil {
		writeRadarError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleDismissHit(w http.ResponseWriter, r *http.Request) {
	userID, id, ok := watchIdentity(w, r)
	if !ok {
		return
	}
	var body struct {
		OccurrenceID uuid.UUID `json:"occurrence_id"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	if err := radar.Dismiss(r.Context(), d.Pool, userID, id, body.OccurrenceID, d.now()); err != nil {
		writeRadarError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleRules(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	all, err := rules.Load(r.Context(), d.Pool, userID)
	if err == nil {
		var yes, no int
		if yes, no, err = rules.Preview(r.Context(), d.Pool, userID, all, d.now(), d.Location); err == nil {
			if all == nil {
				all = []rules.Rule{}
			}
			writeJSON(w, http.StatusOK, map[string]any{"rules": all, "last_week": map[string]int{"yes": yes, "no": no}})
			return
		}
	}
	writeError(w, http.StatusInternalServerError, "internal", "could not load your rules")
}

func (d Deps) handleSetRules(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var body struct {
		Rules []rules.Rule `json:"rules"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	err := rules.Save(r.Context(), d.Pool, userID, body.Rules)
	if errors.Is(err, rules.ErrInvalid) {
		writeError(w, http.StatusBadRequest, "invalid_rule", "that rule cannot be kept")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save your rules")
		return
	}
	d.handleRules(w, r)
}

func (d Deps) handleMusic(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	music, err := mysettings.GetMusic(r.Context(), d.Pool, userID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read your music")
		return
	}
	writeJSON(w, http.StatusOK, music)
}

func (d Deps) handleSetMusic(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var body struct {
		Items []string `json:"items"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	err := mysettings.SetMusic(r.Context(), d.Pool, userID, body.Items)
	if errors.Is(err, mysettings.ErrInvalid) {
		writeError(w, http.StatusBadRequest, "invalid_music", "that list is too long")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save your music")
		return
	}
	d.handleMusic(w, r)
}

func (d Deps) handleSafetyContact(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	contact, err := mysettings.SafetyContactOf(r.Context(), d.Pool, userID)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read your contact")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"contact": contact})
}

func (d Deps) putSafetyContact(w http.ResponseWriter, r *http.Request, contact *mysettings.SafetyContact) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	err := mysettings.SetSafetyContact(r.Context(), d.Pool, userID, contact)
	if errors.Is(err, mysettings.ErrInvalid) {
		writeError(w, http.StatusBadRequest, "invalid_contact", "give a name and a phone number")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save your contact")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleSetSafetyContact(w http.ResponseWriter, r *http.Request) {
	var body mysettings.SafetyContact
	if !decodeJSON(w, r, &body) {
		return
	}
	d.putSafetyContact(w, r, &body)
}

func (d Deps) handleDeleteSafetyContact(w http.ResponseWriter, r *http.Request) {
	d.putSafetyContact(w, r, nil)
}
