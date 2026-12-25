package api

import (
	"html/template"
	"net/http"
	"regexp"
)

var groupCodeShape = regexp.MustCompile(`^[A-Za-z0-9]{4,32}$`)

var groupPage = template.Must(template.New("group").Parse(`<!doctype html>
<html lang="el"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Ομάδα στο carpool</title>
<style>
body{font:18px/1.5 system-ui,sans-serif;max-width:26rem;margin:0 auto;padding:24px;color:#0e1726}
a{display:block;text-align:center;background:#0b4fb3;color:#fff;border-radius:14px;padding:16px;text-decoration:none;font-weight:600}
code{display:block;text-align:center;font-size:32px;font-weight:700;letter-spacing:.08em;margin:16px 0}
</style></head><body>
<h1>Σε κάλεσαν σε μια ομάδα</h1>
<p>Άνοιξε την εφαρμογή ή γράψε τον κωδικό στις «Ομάδες».</p>
<code>{{.Code}}</code>
<a href="{{.AppLink}}">Άνοιγμα στην εφαρμογή</a>
</body></html>`))

// handleGroupPage is where a group's link and QR land. It looks nothing up, so
// it says nothing about whether the code is good or whose it is.
func (d Deps) handleGroupPage(w http.ResponseWriter, r *http.Request) {
	publicHeaders(w)
	w.Header().Set("Content-Security-Policy",
		"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
	code := chiURLParam(r, "code")
	if !groupCodeShape.MatchString(code) {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	// A custom scheme, which html/template would otherwise refuse; the code is
	// letters and digits only.
	_ = groupPage.Execute(w, map[string]any{"Code": code, "AppLink": template.URL("carpool://j/" + code)})
}
