package api

import (
	"errors"
	"html/template"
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
	w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'")
	var title, body string
	if request {
		title = "Περιμένεις οδηγό"
		body = `<p>Η σελίδα ανανεώνεται μόνη της.</p><div id="status">Ρωτάμε τον οδηγό</div><script>setTimeout(()=>location.reload(),10000)</script>`
	} else {
		title = "Τι φεύγει από εδώ"
		body = `<p>Διάλεξε προορισμό και ζήτησε θέση χωρίς λογαριασμό.</p><form method="post" action="/v1/guest/requests"><label>Στάση <input name="stop" required></label><label>Προορισμός <input name="destination" required></label><label>Μικρό όνομα <input name="name" required></label><label>Κινητό <input name="phone" type="tel" required></label><button>Στείλε μου κωδικό</button></form>`
	}
	_ = guestPageTemplate.Execute(w, map[string]any{"Title": title, "Body": template.HTML(body)})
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

type guestRequestBody struct {
	Stop, Phone, Device, Destination, Name string
	WaitUntil                              *time.Time
	Seats                                  int
	Amount                                 *float64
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
		b.Device = r.Header.Get("User-Agent")
	}
	x, e := d.Guest.Create(r.Context(), b.Stop, b.Phone, b.Device, requestIP(r), b.Destination, b.Name, b.WaitUntil, b.Seats, b.Amount)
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
		writeError(w, 409, "guest_code", "the code was not accepted")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
func requestIP(r *http.Request) string {
	h := r.Header.Get("X-Forwarded-For")
	if i := strings.IndexByte(h, ','); i >= 0 {
		h = h[:i]
	}
	if h == "" {
		h = r.RemoteAddr
	}
	if i := strings.LastIndexByte(h, ':'); i > 0 {
		h = h[:i]
	}
	return h
}
