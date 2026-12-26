package api

import (
	"html/template"
	"net/http"
	"net/url"
	"strings"
)

// The public face of the hostname: a page at / that says what this is and how
// to get the app.

// landingPage is plain for the same reason the route page is: no scripts, no
// fonts, nothing fetched from anywhere, so the CSP can forbid all of it.
var landingPage = template.Must(template.New("landing").Parse(`<!doctype html>
<html lang="el"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="description" content="Κοινές καθημερινές διαδρομές στη Θράκη. Ο οδηγός μοιράζεται τα έξοδα της βενζίνης, δεν πουλάει διαδρομή.">
<meta property="og:title" content="carpool · κοινές διαδρομές στη Θράκη">
<meta property="og:description" content="Βρες θέση σε αυτοκίνητο που πάει ήδη προς τα εκεί, ή μοιράσου τα έξοδα της δικής σου διαδρομής.">
<title>carpool · κοινές διαδρομές στη Θράκη</title>
<style>
*{box-sizing:border-box}
body{font-family:system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;background:#f1efea;color:#1d2521;margin:0;line-height:1.5}
main{max-width:34rem;margin:auto;padding:24px 16px 40px}
.brand{display:flex;align-items:center;gap:12px;margin-bottom:28px}
.mark{width:44px;height:44px;border-radius:12px;background:#2d4a3e;display:grid;place-items:center}
.brand b{font-size:1.15rem;color:#2d4a3e}
h1{font-size:1.9rem;line-height:1.15;margin:0 0 12px;letter-spacing:-.01em}
.lede{font-size:1.1rem;color:#4b524e;margin:0 0 24px}
.actions{margin-bottom:32px}
a.button{display:block;text-align:center;background:#2d4a3e;color:#fff;border-radius:999px;padding:14px 16px;text-decoration:none;font-weight:600}
.note{font-size:.9rem;color:#6b716d;margin:-20px 0 32px}
section{background:#fff;border-radius:16px;padding:20px;margin-bottom:12px}
h2{font-size:1.05rem;margin:0 0 10px}
ol{margin:0;padding-left:1.2rem}li{margin:6px 0}
p{margin:8px 0}
.muted{color:#6b716d;font-size:.9rem}
footer{margin-top:24px;font-size:.85rem;color:#6b716d}
footer a{color:#2d4a3e}
</style></head><body><main>
<div class="brand"><div class="mark"><svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true"><path d="M5 18c4 0 3-7 7-7s3-6 7-6" stroke="#fff" stroke-width="2.4" fill="none" stroke-linecap="round"/><circle cx="5" cy="18" r="2.2" fill="#fff"/><circle cx="19" cy="5" r="2.2" fill="#e8873a"/></svg></div><b>carpool</b></div>

<h1>Κοινές καθημερινές διαδρομές στη Θράκη</h1>
<p class="lede">Αν πηγαίνεις κάθε εβδομάδα Αλεξανδρούπολη, Κομοτηνή, Ξάνθη ή Ορεστιάδα, κάποιος άλλος κάνει ήδη τον ίδιο δρόμο. Εδώ βρίσκεστε, και μοιράζεστε τα έξοδα της βενζίνης.</p>

{{if .InstallURL}}<div class="actions"><a class="button" href="{{.InstallURL}}">Κατέβασε την εφαρμογή για Android</a></div>
<p class="note">Για iPhone δεν υπάρχει ακόμη εφαρμογή.</p>{{end}}

<section>
<h2>Πώς δουλεύει</h2>
<ol>
<li><b>Ο οδηγός</b> δημοσιεύει τη διαδρομή που κάνει έτσι κι αλλιώς: από πού, προς τα πού, ποιες μέρες, τι ώρα.</li>
<li><b>Ο επιβάτης</b> ζητά θέση για μια μέρα και μια ώρα. Ρωτάμε έναν έναν τους οδηγούς που περνούν από εκεί.</li>
<li>Όταν κάποιος δεχτεί, συνεννοείστε στη συνομιλία του ταξιδιού. Μετά το ταξίδι, επιβεβαιώνετε και βαθμολογείτε ο ένας τον άλλον.</li>
</ol>
</section>

<section>
<h2>Μοιρασμένα έξοδα, όχι εισιτήριο</h2>
<p>Η εφαρμογή προτείνει ένα ποσό από τη βενζίνη και τα διόδια του κομματιού που ταξιδεύεις. Δεν πληρώνεις μέσα από την εφαρμογή και κανείς δεν βγάζει κέρδος.</p>
</section>

<section>
<h2>Για φοιτητές και όσους πηγαινοέρχονται</h2>
<p>Φτιαγμένο για τις διαδρομές ανάμεσα στις πόλεις της Θράκης, π.χ. ανάμεσα στις σχολές του Δημοκρίτειου. Μια σχολή, ένα γραφείο ή ένα νοσοκομείο μπορεί να φτιάξει δική της ομάδα, ώστε οι διαδρομές να φαίνονται μόνο στα μέλη της.</p>
<p class="muted">Πιλοτική λειτουργία: χρειάζεται κωδικός πρόσκλησης, που τον δίνει όποιος σε κάλεσε. Στην αρχή μπορεί να μη βρεθεί οδηγός αμέσως.</p>
</section>

<footer>Ανοιχτός κώδικας · <a href="https://github.com/angelospk/carpool">github.com/angelospk/carpool</a></footer>
</main></body></html>`))

// releaseCertSHA256 is the certificate digest the flutter-apk workflow checks
// every release APK against. Android App Links accepts links to this host only
// when the page names the same certificate.
const releaseCertSHA256 = "29:3B:78:EE:2F:24:02:04:E4:36:85:1C:CE:AA:73:4E:83:6A:D3:41:47:DE:04:1C:7C:E6:2C:80:3E:08:17:EC"

// handleAssetLinks is the Android App Links statement for the Flutter app.
// When the app is not installed or does not verify, the route page answers,
// with its own custom-scheme button.
func (d Deps) handleAssetLinks(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Cache-Control", "public, max-age=300")
	writeJSON(w, http.StatusOK, []map[string]any{{
		"relation": []string{"delegate_permission/common.handle_all_urls"},
		"target": map[string]any{
			"namespace":                "android_app",
			"package_name":             "gr.carpool.app.flutter",
			"sha256_cert_fingerprints": []string{releaseCertSHA256},
		},
	}})
}

// handleLanding is the page at the root of the hostname.
func (d Deps) handleLanding(w http.ResponseWriter, r *http.Request) {
	h := w.Header()
	h.Set("Content-Type", "text/html; charset=utf-8")
	h.Set("Content-Security-Policy",
		"default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
	h.Set("X-Content-Type-Options", "nosniff")
	h.Set("Referrer-Policy", "strict-origin-when-cross-origin")
	h.Set("Cache-Control", "public, max-age=300")
	if err := landingPage.Execute(w, map[string]any{
		"InstallURL": d.safeInstallURL(),
	}); err != nil {
		// The status line is already gone; nothing better to do than stop.
		return
	}
}

// handleOldWebApp answers the addresses of the Expo web build that used to
// live under /app. A shared route (/app/r/{token}, sent in chats for months)
// goes to its public page; everything else goes to the front page. 302 rather
// than 301: a browser keeps a 301 for good, and a rollback could not undo it.
func handleOldWebApp(w http.ResponseWriter, r *http.Request) {
	to := "/"
	if token, ok := strings.CutPrefix(r.URL.Path, "/app/r/"); ok && token != "" && !strings.Contains(token, "/") {
		to = "/r/" + url.PathEscape(token)
	}
	http.Redirect(w, r, to, http.StatusFound)
}
