package api

import (
	"errors"
	"net"
	"net/http"
	"strings"

	"github.com/google/uuid"

	"carpool/internal/guest"
)

// The driver's side of a guest request. The guest's side is a web page, in
// guest_pages.go.

func (d Deps) handleGuestPending(w http.ResponseWriter, r *http.Request) {
	driver, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	list, err := d.Guest.Pending(r.Context(), driver)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read guest requests")
		return
	}
	out := make([]map[string]any, 0, len(list))
	for _, p := range list {
		out = append(out, map[string]any{
			"id": p.ID, "name": p.Name, "stop": p.Stop, "destination": p.Destination, "seats": p.Seats,
			"depart": p.Depart, "amount_eur": p.Amount, "expires_at": p.ExpiresAt, "revealed": p.Revealed,
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{"requests": out})
}

// handleTripGuests is the guests of a departure, for its driver.
func (d Deps) handleTripGuests(w http.ResponseWriter, r *http.Request) {
	id, driver, ok := guestTarget(w, r)
	if !ok {
		return
	}
	list, err := d.Guest.Aboard(r.Context(), driver, id)
	if err != nil {
		writeGuestError(w, err)
		return
	}
	out := make([]map[string]any, 0, len(list))
	for _, g := range list {
		x := map[string]any{"id": g.ID, "name": g.Name, "seats": g.Seats, "status": g.Status}
		if g.Phone != nil {
			x["phone"] = *g.Phone
		}
		out = append(out, x)
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, map[string]any{"guests": out})
}

// guestTarget reads who is asking about which request.
func guestTarget(w http.ResponseWriter, r *http.Request) (id, driver uuid.UUID, ok bool) {
	driver, ok = callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return id, driver, false
	}
	id, err := uuid.Parse(chiURLParam(r, "id"))
	if err != nil {
		writeError(w, http.StatusNotFound, "not_found", "no such request")
		return id, driver, false
	}
	return id, driver, true
}

func writeGuestError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, guest.ErrNotFound):
		writeError(w, http.StatusNotFound, "not_found", "no such request")
	case errors.Is(err, guest.ErrWrongCode):
		writeError(w, http.StatusConflict, "guest_code", "that is not the code")
	case errors.Is(err, guest.ErrLocked):
		writeError(w, http.StatusConflict, "guest_locked", "too many wrong codes")
	case errors.Is(err, guest.ErrNoDeparture):
		writeError(w, http.StatusConflict, "guest_no_departure", "no departure can take them")
	case errors.Is(err, guest.ErrNoSeats):
		writeError(w, http.StatusConflict, "no_seats", "no seats left")
	default:
		writeError(w, http.StatusInternalServerError, "internal", "could not answer the request")
	}
}

func (d Deps) handleGuestReveal(w http.ResponseWriter, r *http.Request) {
	id, driver, ok := guestTarget(w, r)
	if !ok {
		return
	}
	phone, err := d.Guest.Reveal(r.Context(), id, driver)
	if err != nil {
		writeGuestError(w, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, map[string]any{"phone": phone})
}

func (d Deps) handleGuestAccept(w http.ResponseWriter, r *http.Request) {
	id, driver, ok := guestTarget(w, r)
	if !ok {
		return
	}
	var b struct {
		Code string `json:"code"`
	}
	if !decodeJSON(w, r, &b) {
		return
	}
	if err := d.Guest.Accept(r.Context(), id, driver, strings.TrimSpace(b.Code)); err != nil {
		writeGuestError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleGuestDecline(w http.ResponseWriter, r *http.Request) {
	id, driver, ok := guestTarget(w, r)
	if !ok {
		return
	}
	if err := d.Guest.Decline(r.Context(), id, driver); err != nil {
		writeGuestError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// guestIP is the address a limit counts. X-Real-IP is what Caddy sets and a
// client cannot (see perIP.middleware); X-Forwarded-For is never read.
func guestIP(r *http.Request) string {
	if h := r.Header.Get("X-Real-IP"); net.ParseIP(h) != nil {
		return h
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}
