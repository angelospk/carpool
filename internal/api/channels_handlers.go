package api

import (
	"context"
	"errors"
	"net/http"

	"github.com/google/uuid"

	"carpool/internal/mysettings"
	"carpool/internal/store"
)

// How somebody can be reached once a seat is agreed. A way of contact opens
// between two people only when both allow it.

func (d Deps) handleGetChannels(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	all, err := mysettings.ChannelsOf(r.Context(), d.Pool, []uuid.UUID{userID})
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read your channels")
		return
	}
	writeJSON(w, http.StatusOK, all[userID])
}

func (d Deps) handlePutChannels(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var body mysettings.Channels
	if !decodeJSON(w, r, &body) {
		return
	}
	err := mysettings.SetChannels(r.Context(), d.Pool, userID, body)
	if errors.Is(err, mysettings.ErrInvalid) {
		writeError(w, http.StatusBadRequest, "invalid_channel", "that is not a way of contact")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save your channels")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

var phoneChannels = []string{mysettings.Call, mysettings.WhatsApp, mysettings.Viber}

// closeChannels takes off a trip whatever the caller and each other person do
// not both allow, and says for each what the phone number may be used for.
func (d Deps) closeChannels(ctx context.Context, userID uuid.UUID, trip *store.TripDetail) (map[uuid.UUID][]string, error) {
	ids := []uuid.UUID{userID, trip.Driver.UserID}
	for _, p := range trip.Passengers {
		ids = append(ids, p.UserID)
	}
	all, err := mysettings.ChannelsOf(ctx, d.Pool, ids)
	if err != nil {
		return nil, err
	}
	mine := all[userID]
	open := map[uuid.UUID][]string{}
	closed := func(id uuid.UUID, facebook, instagram **string) (phone bool) {
		if id == userID {
			return true
		}
		theirs := all[id]
		if !mysettings.Both(mine, theirs, mysettings.Messenger) {
			*facebook = nil
		}
		if !mysettings.Both(mine, theirs, mysettings.Instagram) {
			*instagram = nil
		}
		for _, c := range phoneChannels {
			if mysettings.Both(mine, theirs, c) {
				open[id] = append(open[id], c)
			}
		}
		return len(open[id]) > 0
	}
	if !closed(trip.Driver.UserID, &trip.Driver.FacebookHandle, &trip.Driver.InstagramHandle) {
		trip.Driver.Phone = nil
	}
	for i := range trip.Passengers {
		p := &trip.Passengers[i]
		if !closed(p.UserID, &p.FacebookHandle, &p.InstagramHandle) {
			p.Phone = nil
		}
	}
	return open, nil
}
