package api

import (
	"errors"
	"html/template"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"carpool/internal/guest"
)

// The guest's pages: plain HTML that works with no script at all. Forms post
// urlencoded and are answered with a redirect. The Greek is design/screens-f.js.

const guestCookie = "gd"

func (d Deps) guestPageRoutes(r chi.Router) {
	r.Get("/s/{stop}", d.handleGuestStop)
	r.Get("/s/{stop}/ask", d.handleGuestAsk)
	r.Post("/s/{stop}/ask", d.handleGuestAskPost)
	r.Get("/g/{token}", d.handleGuestWait)
	r.Get("/g/{token}/report", d.handleGuestReportForm)
	r.Post("/g/{token}/{action}", d.handleGuestAction)
}

func guestHeaders(w http.ResponseWriter) {
	publicHeaders(w)
	h := w.Header()
	h.Set("Content-Security-Policy",
		"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'")
	h.Set("Content-Type", "text/html; charset=utf-8")
}

type guestPage struct {
	Screen, Title string
	// Refresh reloads a page that is waiting on somebody else, in seconds.
	Refresh int
	Error   string
	// Stop screen.
	Stop       guest.Stop
	Chips      []guestLink
	Rides      []guestRide
	Picked     *guestRide
	Empty      string
	InstallURL string
	// Ask screen.
	Summary, Name, Phone, Until, Destination, Ride, Token, Code string
	AskDestination                                              bool
	Seats                                                       int
	// Waiting page.
	View                                   guest.View
	Digits                                 []string
	Depart, Deadline, Driver, Car, SMSLink string
}

type guestLink struct {
	Label, URL string
	On         bool
}

type guestRide struct {
	ID, Time, Destination, Detail, URL, AskURL string
	On                                         bool
}

func renderGuest(w http.ResponseWriter, status int, p guestPage) {
	w.WriteHeader(status)
	_ = guestTemplate.Execute(w, p)
}

func (d Deps) guestGone(w http.ResponseWriter, err error) {
	if errors.Is(err, guest.ErrNotFound) {
		renderGuest(w, http.StatusNotFound, guestPage{Screen: "message", Title: "Δεν βρέθηκε"})
		return
	}
	renderGuest(w, http.StatusInternalServerError, guestPage{Screen: "message", Title: "Δεν έγινε. Δοκίμασε ξανά"})
}

func (d Deps) athensHM(t time.Time) string { return t.In(d.Guest.Location).Format("15:04") }

func euroText(v float64) string {
	s := strconv.FormatFloat(v, 'f', 2, 64)
	return strings.Replace(strings.TrimSuffix(s, ".00"), ".", ",", 1) + " €"
}

func amountText(v *float64) string {
	switch {
	case v == nil:
		return ""
	case *v == 0:
		return "δωρεάν"
	default:
		return "έως " + euroText(*v)
	}
}

func seatsText(n int) string {
	if n == 1 {
		return "1 θέση"
	}
	return strconv.Itoa(n) + " θέσεις"
}

// device is the random cookie that stands for this browser.
func (d Deps) device(w http.ResponseWriter, r *http.Request) {
	if _, err := r.Cookie(guestCookie); err == nil {
		return
	}
	v, err := guest.NewToken()
	if err != nil {
		return
	}
	http.SetCookie(w, &http.Cookie{
		Name: guestCookie, Value: v, Path: "/s/", MaxAge: 30 * 24 * 3600,
		HttpOnly: true, SameSite: http.SameSiteLaxMode, Secure: !d.DevMode,
	})
}

func (d Deps) guestRides(r *http.Request, stop guest.Stop) ([]guestRide, []guest.Ride, error) {
	rides, err := d.Guest.Rides(r.Context(), stop.ID)
	if err != nil {
		return nil, nil, err
	}
	out := make([]guestRide, 0, len(rides))
	for _, x := range rides {
		detail := seatsText(x.Seats)
		if a := amountText(x.Amount); a != "" {
			detail += ", " + a
		}
		out = append(out, guestRide{
			ID: x.ID.String(), Time: d.athensHM(x.Depart), Destination: x.Destination, Detail: detail,
		})
	}
	return out, rides, nil
}

func (d Deps) handleGuestStop(w http.ResponseWriter, r *http.Request) {
	guestHeaders(w)
	stop, err := d.Guest.Stop(r.Context(), chiURLParam(r, "stop"))
	if err != nil {
		d.guestGone(w, err)
		return
	}
	all, _, err := d.guestRides(r, stop)
	if err != nil {
		d.guestGone(w, err)
		return
	}
	to, picked := r.URL.Query().Get("to"), r.URL.Query().Get("ride")
	base := "/s/" + stop.Slug
	p := guestPage{
		Screen: "stop", Title: "Τι φεύγει από εδώ", Stop: stop, InstallURL: d.safeInstallURL(),
		Chips: []guestLink{{Label: "Όλα", URL: base, On: to == ""}},
	}
	var seen []string
	for _, x := range all {
		if !slices.Contains(seen, x.Destination) {
			seen = append(seen, x.Destination)
			p.Chips = append(p.Chips, guestLink{
				Label: x.Destination, URL: base + "?" + url.Values{"to": {x.Destination}}.Encode(), On: to == x.Destination,
			})
		}
		if to != "" && x.Destination != to {
			continue
		}
		q := url.Values{"ride": {x.ID}}
		if to != "" {
			q.Set("to", to)
		}
		x.URL = base + "?" + q.Encode()
		x.AskURL = base + "/ask?" + url.Values{"ride": {x.ID}}.Encode()
		x.On = x.ID == picked
		p.Rides = append(p.Rides, x)
	}
	if len(p.Rides) > 0 {
		i := max(slices.IndexFunc(p.Rides, func(x guestRide) bool { return x.On }), 0)
		p.Rides[i].On = true
		p.Picked = &p.Rides[i]
	} else if to != "" {
		p.Empty = "Κανείς για " + to + " ακόμα. Πες πού περιμένεις και ρωτάμε όποιον περνά."
	} else {
		p.Empty = "Πες πού περιμένεις και ρωτάμε όποιον περνά."
	}
	p.Destination = to
	d.device(w, r)
	renderGuest(w, http.StatusOK, p)
}

// askPage fills in the «Πώς θα σε βρει;» screen from what was chosen so far.
func (d Deps) askPage(r *http.Request, stop guest.Stop, v url.Values) (guestPage, error) {
	p := guestPage{
		Screen: "ask", Title: "Πώς θα σε βρει;", Stop: stop,
		Name: v.Get("name"), Phone: v.Get("phone"), Until: v.Get("until"),
		Destination: v.Get("to"), Ride: v.Get("ride"), Seats: 1,
		Summary: "Ρωτάμε όσους περνούν και παίρνουν επισκέπτες",
	}
	if n, err := strconv.Atoi(v.Get("seats")); err == nil {
		p.Seats = n
	}
	if p.Ride != "" {
		rides, _, err := d.guestRides(r, stop)
		if err != nil {
			return p, err
		}
		i := slices.IndexFunc(rides, func(x guestRide) bool { return x.ID == p.Ride })
		if i < 0 {
			p.Ride = ""
			p.Error = "Αυτή η διαδρομή δεν είναι πια διαθέσιμη."
		} else {
			x := rides[i]
			p.Destination = x.Destination
			p.Summary = x.Destination + ", " + x.Time
			if _, money, ok := strings.Cut(x.Detail, ", "); ok {
				p.Summary += ", " + money
			}
		}
	}
	p.AskDestination = p.Ride == ""
	if p.Until == "" {
		p.Until = d.athensHM(d.Guest.Clock.Now().Add(time.Hour))
	}
	return p, nil
}

func (d Deps) handleGuestAsk(w http.ResponseWriter, r *http.Request) {
	guestHeaders(w)
	stop, err := d.Guest.Stop(r.Context(), chiURLParam(r, "stop"))
	if err != nil {
		d.guestGone(w, err)
		return
	}
	p, err := d.askPage(r, stop, r.URL.Query())
	if err != nil {
		d.guestGone(w, err)
		return
	}
	d.device(w, r)
	renderGuest(w, http.StatusOK, p)
}

// waitUntil reads «18:30» as the next time the Athens clock says so.
func (d Deps) waitUntil(v string) (*time.Time, bool) {
	if v == "" {
		return nil, true
	}
	t, err := time.ParseInLocation("15:04", v, d.Guest.Location)
	if err != nil {
		return nil, false
	}
	now := d.Guest.Clock.Now().In(d.Guest.Location)
	at := time.Date(now.Year(), now.Month(), now.Day(), t.Hour(), t.Minute(), 0, 0, d.Guest.Location)
	if !at.After(now) {
		at = at.AddDate(0, 0, 1)
	}
	return &at, true
}

// handleGuestAskPost is both buttons of the form: the first shows the code, the
// second sends the request that the code belongs to.
func (d Deps) handleGuestAskPost(w http.ResponseWriter, r *http.Request) {
	guestHeaders(w)
	r.Body = http.MaxBytesReader(w, r.Body, 4<<10)
	if err := r.ParseForm(); err != nil {
		renderGuest(w, http.StatusBadRequest, guestPage{Screen: "message", Title: "Δεν έγινε. Δοκίμασε ξανά"})
		return
	}
	stop, err := d.Guest.Stop(r.Context(), chiURLParam(r, "stop"))
	if err != nil {
		d.guestGone(w, err)
		return
	}
	p, err := d.askPage(r, stop, r.PostForm)
	if err != nil {
		d.guestGone(w, err)
		return
	}
	fail := func(status int, msg string) {
		d.device(w, r)
		p.Error, p.Token, p.Code = msg, "", ""
		renderGuest(w, status, p)
	}
	const unreadable = "Γράψε προορισμό, μικρό όνομα, κινητό και μια ώρα μέσα στις επόμενες 12."
	// The cookie is the device the limits count, and a form posted from
	// another site does not carry it.
	cookie, err := r.Cookie(guestCookie)
	if err != nil {
		fail(http.StatusForbidden, "Πάτα ξανά. Χρειάζονται cookies.")
		return
	}
	if p.Error != "" {
		fail(http.StatusConflict, p.Error)
		return
	}
	wait, ok := d.waitUntil(r.PostForm.Get("until"))
	_, phoneOK := guest.Phone(p.Phone)
	if !ok || !phoneOK || strings.TrimSpace(p.Name) == "" || strings.TrimSpace(p.Destination) == "" {
		fail(http.StatusUnprocessableEntity, unreadable)
		return
	}
	token := r.PostForm.Get("token")
	if token == "" {
		if token, err = guest.NewToken(); err != nil {
			d.guestGone(w, err)
			return
		}
		p.Token, p.Code = token, guest.Code(token)
		p.Digits = strings.Split(p.Code, "")
		renderGuest(w, http.StatusOK, p)
		return
	}
	in := guest.Input{
		Stop: stop.Slug, Token: token, Name: p.Name, Phone: p.Phone, Device: cookie.Value,
		IP: guestIP(r), Destination: p.Destination, Wait: wait, Seats: p.Seats,
	}
	if p.Ride != "" {
		id, err := uuid.Parse(p.Ride)
		if err != nil {
			fail(http.StatusUnprocessableEntity, unreadable)
			return
		}
		in.Ride = &id
	}
	switch err := d.Guest.Create(r.Context(), in); {
	case errors.Is(err, guest.ErrAlreadyOpen):
		fail(http.StatusConflict, "Έχεις ήδη ανοιχτό αίτημα.")
	case errors.Is(err, guest.ErrLimit):
		fail(http.StatusTooManyRequests, "Πολλά αιτήματα σήμερα. Δοκίμασε αύριο.")
	case errors.Is(err, guest.ErrNoSeats):
		fail(http.StatusConflict, "Δεν μένουν τόσες θέσεις.")
	case errors.Is(err, guest.ErrNoDeparture):
		fail(http.StatusConflict, "Αυτή η διαδρομή δεν είναι πια διαθέσιμη.")
	case errors.Is(err, guest.ErrInvalid):
		fail(http.StatusUnprocessableEntity, unreadable)
	case err != nil:
		d.guestGone(w, err)
	default:
		http.Redirect(w, r, "/g/"+token, http.StatusSeeOther)
	}
}

func (d Deps) handleGuestWait(w http.ResponseWriter, r *http.Request) {
	guestHeaders(w)
	token := chiURLParam(r, "token")
	v, err := d.Guest.View(r.Context(), token)
	if err != nil {
		d.guestGone(w, err)
		return
	}
	p := guestPage{
		Screen: "wait", Title: "Περιμένεις οδηγό", View: v, Token: token,
		Digits: strings.Split(v.Code, ""), Deadline: d.athensHM(v.ExpiresAt), InstallURL: d.safeInstallURL(),
	}
	switch v.Status {
	case "open", "contacted":
		p.Refresh = 10
	case "accepted":
		p.Refresh = 30
		p.Depart = d.athensHM(v.Depart)
		article := map[string]string{"male": "ο ", "female": "η "}[v.Gender]
		p.Driver = article + v.Driver
		p.Car = strings.TrimSpace(v.Colour + " " + v.Model)
		if v.Driver != "" {
			text := "Έρχεται " + p.Driver + " στις " + p.Depart + ", " + p.Car + " " + v.Plate
			p.SMSLink = "sms:?&body=" + strings.ReplaceAll(url.QueryEscape(text), "+", "%20")
		}
	}
	renderGuest(w, http.StatusOK, p)
}

func (d Deps) handleGuestReportForm(w http.ResponseWriter, r *http.Request) {
	guestHeaders(w)
	token := chiURLParam(r, "token")
	if _, err := d.Guest.View(r.Context(), token); err != nil {
		d.guestGone(w, err)
		return
	}
	renderGuest(w, http.StatusOK, guestPage{Screen: "report", Title: "Αναφορά", Token: token})
}

func (d Deps) handleGuestAction(w http.ResponseWriter, r *http.Request) {
	guestHeaders(w)
	r.Body = http.MaxBytesReader(w, r.Body, 4<<10)
	token := chiURLParam(r, "token")
	var err error
	switch chiURLParam(r, "action") {
	case "cancel":
		err = d.Guest.Cancel(r.Context(), token)
	case "others":
		err = d.Guest.Widen(r.Context(), token)
	case "report":
		if err = d.Guest.Report(r.Context(), token, r.PostFormValue("reason")); err == nil {
			renderGuest(w, http.StatusOK, guestPage{Screen: "message", Title: "Η αναφορά στάλθηκε", Token: token})
			return
		}
	default:
		err = guest.ErrNotFound
	}
	switch {
	case errors.Is(err, guest.ErrDeparted):
		renderGuest(w, http.StatusConflict, guestPage{Screen: "message", Title: "Η διαδρομή έχει ήδη ξεκινήσει", Token: token})
	case errors.Is(err, guest.ErrInvalid):
		renderGuest(w, http.StatusUnprocessableEntity, guestPage{Screen: "report", Title: "Αναφορά", Token: token})
	case err != nil:
		d.guestGone(w, err)
	default:
		http.Redirect(w, r, "/g/"+token, http.StatusSeeOther)
	}
}

var guestTemplate = template.Must(template.New("guest").Funcs(template.FuncMap{
	// The only non-http link on the page; its text is percent-encoded above.
	"sms": func(s string) template.URL { return template.URL(s) },
}).Parse(`<!doctype html>
<html lang="el">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
{{if .Refresh}}<meta http-equiv="refresh" content="{{.Refresh}}">{{end}}
<title>{{.Title}}</title>
<style>
:root{--blue:#0b4fb3;--link:#0b4fb3;--yellow:#ffcf24;--ink:#0e1726;--text2:#4b5668;--fill:#eef2f7;--line:#e1e7ef;--bg:#fff;--bad:#b42318}
@media (prefers-color-scheme:dark){:root{--blue:#2467d1;--link:#9cc0ff;--ink:#eef3fa;--text2:#a9b7cc;--fill:#1d2a42;--line:#2a3854;--bg:#0f1828;--bad:#ffa296}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:17px/1.35 "Sofia Sans",system-ui,sans-serif}
main{max-width:28rem;margin:auto;padding:16px 20px 32px;display:flex;flex-direction:column;gap:12px}
h1{font-size:28px;line-height:1.15;margin:0}
h2{font-size:22px;margin:8px 0 0}
p{margin:0}
a{color:var(--link)}
.sign{background:var(--blue);border-radius:12px;color:var(--yellow);font-weight:700;font-size:28px;padding:10px 14px}
.chips{display:flex;flex-wrap:wrap;gap:8px}
.chip{min-height:44px;display:inline-flex;align-items:center;padding:0 14px;border-radius:12px;background:var(--fill);color:var(--ink);font-weight:600;text-decoration:none}
.chip.on{background:var(--blue);color:#fff}
.row{display:flex;align-items:center;gap:12px;min-height:60px;border-bottom:1px solid var(--line);color:var(--ink);text-decoration:none}
.row b{display:block}
.row span span,.s{color:var(--text2);font-size:15px}
.time{font-size:26px;font-weight:700;width:68px}
.dot{width:20px;height:20px;border-radius:10px;border:2px solid var(--line);flex:none}
.on .dot{border:6px solid var(--link)}
.btn{display:flex;align-items:center;justify-content:center;width:100%;min-height:58px;padding:8px 14px;text-align:center;border:0;border-radius:14px;background:var(--blue);color:#fff;font:600 19px "Sofia Sans",system-ui,sans-serif;text-decoration:none;cursor:pointer}
.btn.q{background:var(--fill);color:var(--ink);min-height:52px;font-size:17px}
.btn.plain{background:none;color:var(--ink);min-height:48px;font-size:17px}
.btn.bad{color:var(--bad)}
label{display:block;background:var(--fill);border-radius:14px;padding:8px 16px;color:var(--text2);font-size:15px}
input,select,textarea{display:block;width:100%;border:0;background:transparent;color:var(--ink);font:700 19px "Sofia Sans",system-ui,sans-serif;min-height:30px}
textarea{background:var(--fill);border-radius:14px;padding:12px;font-weight:400}
.digits{display:flex;gap:8px;justify-content:center}
.digits span{width:52px;height:58px;border-radius:12px;background:var(--fill);display:grid;place-items:center;font-size:32px;font-weight:700}
.plate{border:2px solid #0e1726;border-radius:6px;background:#fff;color:#0e1726;font-weight:700;font-size:22px;padding:2px 10px;white-space:nowrap}
.card{background:var(--fill);border-radius:14px;padding:16px;display:flex;align-items:center;gap:12px}
.card>span:first-child{flex:1}
.error{color:var(--bad);font-weight:600}
.c{text-align:center}
form{display:flex;flex-direction:column;gap:8px;margin:0}
:focus-visible{outline:3px solid var(--link);outline-offset:2px}
</style>
</head>
<body><main>
{{if eq .Screen "stop"}}
<div class="sign">{{.Stop.Label}}</div>
<h1>Πού πας από εδώ;</h1>
<nav class="chips">{{range .Chips}}<a class="chip{{if .On}} on{{end}}" href="{{.URL}}">{{.Label}}</a>{{end}}</nav>
<div>{{range .Rides}}<a class="row{{if .On}} on{{end}}" href="{{.URL}}"{{if .On}} aria-current="true"{{end}}><i class="dot"></i><span class="time">{{.Time}}</span><span><b>{{.Destination}}</b><span>{{.Detail}}</span></span></a>{{end}}</div>
{{with .Empty}}<p>{{.}}</p>{{end}}
{{with .Picked}}<a class="btn" href="{{.AskURL}}">Ζήτησε θέση στις {{.Time}}</a>{{end}}
<a class="btn{{if .Picked}} q{{end}}" href="/s/{{.Stop.Slug}}/ask{{if .Destination}}?to={{.Destination}}{{end}}">Ρώτα όποιον περνά</a>
{{with .InstallURL}}<a class="btn plain" href="{{.}}">Κατέβασε την εφαρμογή</a>{{end}}
{{else if eq .Screen "ask"}}
<a href="/s/{{.Stop.Slug}}">Πίσω</a>
<h1>Πώς θα σε βρει;</h1>
<p class="s">{{.Summary}}</p>
{{with .Error}}<p class="error" role="alert">{{.}}</p>{{end}}
<form method="post" action="/s/{{.Stop.Slug}}/ask">
<input type="hidden" name="ride" value="{{.Ride}}">
<label>Περιμένω<input value="{{.Stop.Label}}" readonly></label>
{{if .AskDestination}}<label>Πού πας από εδώ;<input name="to" value="{{.Destination}}" required maxlength="80"></label>{{end}}
<label>Μικρό όνομα<input name="name" value="{{.Name}}" required maxlength="40" autocomplete="given-name"></label>
<label>Κινητό<input name="phone" type="tel" value="{{.Phone}}" required maxlength="20" autocomplete="tel"></label>
<p><b>Να σε βρει με</b> Κλήση</p>
<label>Περιμένω έως<input name="until" type="time" value="{{.Until}}" required></label>
<label>Άτομα<input name="seats" type="number" min="1" max="4" value="{{.Seats}}" required></label>
<p class="s c">Το κινητό σου το βλέπει μόνο οδηγός που θέλει να σε πάρει. Σβήνεται αύριο, εκτός αν γίνει αναφορά.</p>
{{if .Token}}
<input type="hidden" name="token" value="{{.Token}}">
<div class="digits" aria-label="Κωδικός για τον οδηγό">{{range .Digits}}<span>{{.}}</span>{{end}}</div>
<button class="btn">Στείλε το αίτημα</button>
{{else}}<button class="btn">Δείξε τον τετραψήφιο κωδικό</button>{{end}}
</form>
{{else if eq .Screen "wait"}}
{{$v := .View}}
{{if or (eq $v.Status "open") (eq $v.Status "contacted")}}
{{if eq $v.Status "open"}}<h1>Ρωτάμε τον οδηγό</h1><p>Απαντά έως {{.Deadline}}. Κράτα το κινητό κοντά σου.</p>
{{else}}<h1>Σε παίρνει τηλέφωνο</h1><p>Σήκωσέ το για να τα πείτε.</p>{{end}}
<div class="digits" aria-label="Κωδικός για τον οδηγό">{{range .Digits}}<span>{{.}}</span>{{end}}</div>
{{if and (eq $v.Status "open") $v.Named}}<form method="post" action="/g/{{.Token}}/others"><button class="btn q">Ρώτα και άλλους</button></form>{{end}}
<form method="post" action="/g/{{.Token}}/cancel"><button class="btn plain">Άκυρο</button></form>
{{else if and (eq $v.Status "accepted") $v.RideCancelled}}<h1>Η διαδρομή ακυρώθηκε</h1><a class="btn" href="/s/{{$v.StopSlug}}">Τι φεύγει από εδώ</a>
{{else if eq $v.Status "accepted"}}
{{if .Driver}}<h1>Έρχεται {{.Driver}} στις {{.Depart}}</h1>{{end}}
<div class="card"><span><b>{{.Car}}</b><br><span class="s">{{$v.StopLabel}}</span></span>{{with $v.Plate}}<span class="plate">{{.}}</span>{{end}}</div>
<div class="digits" aria-label="Κωδικός για τον οδηγό">{{range .Digits}}<span>{{.}}</span>{{end}}</div>
{{with .SMSLink}}<a class="btn q" href="{{sms .}}">Στείλ’ το σε κάποιον δικό σου</a>{{end}}
{{with .InstallURL}}<a class="btn" href="{{.}}">Δες τον στον χάρτη, με την εφαρμογή</a>{{end}}
{{if not $v.RideDone}}<form method="post" action="/g/{{.Token}}/cancel"><button class="btn plain bad">Δεν θα πάω τελικά</button></form>{{end}}
{{else}}
<h1>{{if eq $v.Status "declined"}}Δεν κανονίστηκε{{else if eq $v.Status "cancelled"}}Το αίτημα ακυρώθηκε{{else}}Το αίτημα έληξε{{end}}</h1>
<a class="btn" href="/s/{{$v.StopSlug}}">Τι φεύγει από εδώ</a>
{{end}}
<a href="/g/{{.Token}}/report">Αναφορά</a>
{{else if eq .Screen "report"}}
<a href="/g/{{.Token}}">Πίσω</a>
<h1>Αναφορά</h1>
<form method="post" action="/g/{{.Token}}/report"><textarea name="reason" rows="5" maxlength="500" required aria-label="Τι έγινε"></textarea><button class="btn">Στείλε την αναφορά</button></form>
{{else}}
<h1>{{.Title}}</h1>
{{if .Token}}<a href="/g/{{.Token}}">Πίσω</a>{{end}}
{{end}}
</main></body>
</html>`))
