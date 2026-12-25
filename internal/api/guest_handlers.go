package api

import (
	"errors"
	"html/template"
	"net"
	"net/http"
	"strings"
	"time"

	"carpool/internal/guest"
	"github.com/google/uuid"
)

func (d Deps) handleGuestStop(w http.ResponseWriter, r *http.Request) { d.guestPage(w, r, false) }
func (d Deps) handleGuestPage(w http.ResponseWriter, r *http.Request) { d.guestPage(w, r, true) }
func (d Deps) guestPage(w http.ResponseWriter, r *http.Request, request bool) {
	publicHeaders(w)
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'")
	var title, body string
	if request {
		title = "Περιμένεις οδηγό"
		x, e := d.Guest.ByToken(r.Context(), chiURLParam(r, "token"))
		if e == nil {
			body = `<p>Η σελίδα ανανεώνεται μόνη της.</p><div id="status">` + template.HTMLEscapeString(x.Status) + `</div><script>setTimeout(()=>location.reload(),10000)</script>`
		} else {
			body = `<p>Το αίτημα δεν βρέθηκε.</p>`
		}
	} else {
		title = "Τι φεύγει από εδώ"
		stop := chiURLParam(r, "stop")
		body = `<p>Διάλεξε προορισμό και ζήτησε θέση χωρίς λογαριασμό.</p><form method="post" action="/s/` + template.HTMLEscapeString(stop) + `"><input type="hidden" name="stop" value="` + template.HTMLEscapeString(stop) + `"><label>Προορισμός <input name="destination" required></label><label>Μικρό όνομα <input name="name" required></label><label>Κινητό <input name="phone" type="tel" required></label><label>Συσκευή <input name="device" required></label><button>Στείλε μου κωδικό</button></form>`
	}
	_ = guestPageTemplate.Execute(w, map[string]any{"Title": title, "Body": template.HTML(body)})
}

func (d Deps) handleGuestStopPost(w http.ResponseWriter, r *http.Request) {
	if err := r.ParseForm(); err != nil {
		http.Error(w, "bad form", http.StatusBadRequest)
		return
	}
	stop := chiURLParam(r, "stop")
	x, e := d.Guest.Create(r.Context(), stop, r.FormValue("phone"), r.FormValue("device"), requestIP(r), r.FormValue("destination"), r.FormValue("name"), nil, 1, nil, nil)
	if e != nil {
		writeError(w, http.StatusBadRequest, "invalid_request", "the request was rejected")
		return
	}
	w.Header().Set("Location", "/g/"+x.Token)
	w.WriteHeader(http.StatusSeeOther)
}

var guestPageTemplate = template.Must(template.New("guest").Parse(`<!doctype html><html lang="el"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{{.Title}}</title><style>body{font-family:system-ui;background:#f6f5f1;color:#1d2521;margin:0;padding:24px}main{max-width:28rem;margin:auto;background:#fff;border-radius:16px;padding:24px}h1{font-size:1.5rem}label{display:block;margin:14px 0}input{display:block;width:100%;box-sizing:border-box;padding:12px;border:1px solid #bbb;border-radius:8px}button{width:100%;padding:13px;border:0;border-radius:24px;background:#2f5d50;color:white;font-size:1rem}</style><main><h1>{{.Title}}</h1>{{.Body}}</main></html>`))

func (d Deps) handleGuestStopJSON(w http.ResponseWriter, r *http.Request) {
	if d.Guest == nil {
		writeError(w, 404, "not_found", "no such stop")
		return
	}
	stop, e := d.Guest.Stop(r.Context(), chiURLParam(r, "stop"))
	if errors.Is(e, guest.ErrNotFound) {
		writeError(w, 404, "not_found", "no such stop")
		return
	}
	if e != nil {
		writeError(w, 500, "internal", "could not read stop")
		return
	}
	opts, e := d.Guest.Options(r.Context(), stop.ID)
	if e != nil {
		writeError(w, 500, "internal", "could not read departures")
		return
	}
	writeJSON(w, 200, map[string]any{"slug": stop.Slug, "label": stop.Label, "options": opts})
}

func (d Deps) handleCreateGuestStop(w http.ResponseWriter, r *http.Request) {
	if _, ok := callerID(r.Context()); !ok || d.Guest == nil {
		writeError(w, 401, "unauthorized", "a bearer token is required")
		return
	}
	var b struct {
		Slug, Label         string
		Latitude, Longitude *float64
	}
	if !decodeJSON(w, r, &b) {
		return
	}
	x, err := d.Guest.CreateStop(r.Context(), strings.TrimSpace(b.Slug), strings.TrimSpace(b.Label), b.Latitude, b.Longitude)
	if err != nil {
		writeError(w, 400, "invalid_request", "the stop was rejected")
		return
	}
	writeJSON(w, 201, x)
}

type guestRequestBody struct {
	Stop, Phone, Device, Destination, Name string
	WaitUntil                              *time.Time
	Seats                                  int
	Amount                                 *float64
	OccurrenceID                           *uuid.UUID `json:"occurrence_id"`
}

func (d Deps) handleCreateGuest(w http.ResponseWriter, r *http.Request) {
	if d.Guest == nil {
		writeError(w, 404, "not_found", "guest is unavailable")
		return
	}
	var b guestRequestBody
	if !decodeJSON(w, r, &b) {
		return
	}
	if b.Device == "" {
		writeError(w, 400, "device_required", "a device id is required")
		return
	}
	x, e := d.Guest.Create(r.Context(), b.Stop, b.Phone, b.Device, requestIP(r), b.Destination, b.Name, b.WaitUntil, b.Seats, b.Amount, b.OccurrenceID)
	switch {
	case errors.Is(e, guest.ErrLimit):
		writeError(w, 429, "guest_limit", "try again tomorrow")
	case errors.Is(e, guest.ErrAlreadyOpen):
		writeError(w, 409, "guest_open", "you already have an open request")
	case errors.Is(e, guest.ErrNotFound):
		writeError(w, 404, "not_found", "no such stop")
	case e != nil:
		writeError(w, 400, "invalid_request", "the request was rejected")
	default:
		writeJSON(w, 201, map[string]any{"token": x.Token, "request_id": x.ID, "code": x.Code, "status": x.Status})
	}
}
func (d Deps) handleGuestStatus(w http.ResponseWriter, r *http.Request) {
	if d.Guest == nil {
		writeError(w, 404, "not_found", "guest is unavailable")
		return
	}
	x, e := d.Guest.ByToken(r.Context(), chiURLParam(r, "token"))
	if errors.Is(e, guest.ErrNotFound) {
		writeError(w, 404, "not_found", "no such request")
		return
	}
	if e != nil {
		writeError(w, 500, "internal", "could not read request")
		return
	}
	writeJSON(w, 200, map[string]any{"status": x.Status, "destination": x.Destination, "name": x.Name, "seats": x.Seats, "amount_eur": x.Amount, "created_at": x.CreatedAt})
}

func (d Deps) handleGuestCancel(w http.ResponseWriter, r *http.Request) {
	if d.Guest == nil {
		writeError(w, 404, "not_found", "guest is unavailable")
		return
	}
	if err := d.Guest.Cancel(r.Context(), chiURLParam(r, "token")); errors.Is(err, guest.ErrNotFound) {
		writeError(w, 404, "not_found", "no such request")
		return
	} else if err != nil {
		writeError(w, 500, "internal", "could not cancel request")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleGuestReport(w http.ResponseWriter, r *http.Request) {
	if d.Guest == nil {
		writeError(w, 404, "not_found", "guest is unavailable")
		return
	}
	var b struct {
		Reason string `json:"reason"`
	}
	if !decodeJSON(w, r, &b) {
		return
	}
	if err := d.Guest.Report(r.Context(), chiURLParam(r, "token"), strings.TrimSpace(b.Reason)); errors.Is(err, guest.ErrNotFound) {
		writeError(w, 404, "not_found", "no such request")
		return
	} else if err != nil {
		writeError(w, 400, "invalid_request", "the report was rejected")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
func (d Deps) handleGuestPending(w http.ResponseWriter, r *http.Request) {
	id, ok := callerID(r.Context())
	if !ok || d.Guest == nil {
		writeError(w, 401, "unauthorized", "a bearer token is required")
		return
	}
	x, e := d.Guest.Pending(r.Context(), id)
	if e != nil {
		writeError(w, 500, "internal", "could not read guest requests")
		return
	}
	out := make([]map[string]any, 0, len(x))
	for _, q := range x {
		out = append(out, map[string]any{"id": q.ID, "phone": q.Phone, "destination": q.Destination, "name": q.Name, "wait_until": q.WaitUntil, "seats": q.Seats, "amount_eur": q.Amount, "status": q.Status, "created_at": q.CreatedAt})
	}
	writeJSON(w, 200, map[string]any{"requests": out})
}
func (d Deps) handleGuestReveal(w http.ResponseWriter, r *http.Request) {
	id, ok := callerID(r.Context())
	if !ok || d.Guest == nil {
		writeError(w, 401, "unauthorized", "a bearer token is required")
		return
	}
	rid, e := uuid.Parse(chiURLParam(r, "id"))
	if e != nil {
		writeError(w, 404, "not_found", "no such request")
		return
	}
	phone, e := d.Guest.Reveal(r.Context(), rid, id)
	if errors.Is(e, guest.ErrNotEligible) {
		writeError(w, 403, "guest_not_allowed", "this driver cannot take guest requests")
		return
	}
	if e != nil {
		writeError(w, 404, "not_found", "no such request")
		return
	}
	writeJSON(w, 200, map[string]any{"phone": phone})
}
func (d Deps) handleGuestAnswer(w http.ResponseWriter, r *http.Request) {
	id, ok := callerID(r.Context())
	if !ok || d.Guest == nil {
		writeError(w, 401, "unauthorized", "a bearer token is required")
		return
	}
	rid, e := uuid.Parse(chiURLParam(r, "id"))
	if e != nil {
		writeError(w, 404, "not_found", "no such request")
		return
	}
	var b struct {
		Code   string `json:"code"`
		Accept bool   `json:"accept"`
	}
	if !decodeJSON(w, r, &b) {
		return
	}
	if e = d.Guest.Answer(r.Context(), rid, id, strings.TrimSpace(b.Code), b.Accept); e != nil {
		if errors.Is(e, guest.ErrNoDeparture) || errors.Is(e, guest.ErrNoSeats) {
			writeError(w, 409, "guest_no_departure", e.Error())
			return
		}
		writeError(w, 409, "guest_code", "the code was not accepted")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
func requestIP(r *http.Request) string {
	if h := r.Header.Get("X-Real-IP"); net.ParseIP(strings.TrimSpace(h)) != nil {
		return strings.TrimSpace(h)
	}
	h, _, err := net.SplitHostPort(r.RemoteAddr)
	if err == nil && net.ParseIP(h) != nil {
		return h
	}
	return r.RemoteAddr
}
