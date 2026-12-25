package api

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func ready(context.Context) error { return nil }

func get(t *testing.T, h http.Handler, method, path string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(method, path, nil))
	return rec
}

// Android claims the public hostname's route links only when the host proves
// the app signature. The release key's fingerprint is pinned in flutter-apk.
func TestAndroidAppLinksAssetLinksNamesTheReleaseApp(t *testing.T) {
	h := NewRouter(Deps{Ready: ready})
	rec := get(t, h, http.MethodGet, "/.well-known/assetlinks.json")
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /.well-known/assetlinks.json = %d, want 200", rec.Code)
	}
	if ct := rec.Header().Get("Content-Type"); !strings.HasPrefix(ct, "application/json") {
		t.Fatalf("Content-Type = %q, want application/json", ct)
	}
	body := rec.Body.String()
	for _, want := range []string{
		"delegate_permission/common.handle_all_urls",
		"gr.carpool.app.flutter",
		"29:3B:78:EE:2F:24:02:04:E4:36:85:1C:CE:AA:73:4E:83:6A:D3:41:47:DE:04:1C:7C:E6:2C:80:3E:08:17:EC",
	} {
		if !strings.Contains(body, want) {
			t.Errorf("assetlinks.json lacks %q: %s", want, body)
		}
	}
	if s := strings.TrimSpace(body); !strings.HasPrefix(s, "[") || !strings.HasSuffix(s, "]") {
		t.Errorf("assetlinks.json is not a JSON array: %s", body)
	}
}

// The root of the public hostname used to be a JSON 404. It is the address
// people are given, so it says what this is and how to get the app.
func TestLandingPageSaysWhatThisIsAndHowToGetIt(t *testing.T) {
	h := NewRouter(Deps{Ready: ready, InstallURL: "https://carpool.example/get"})

	rec := get(t, h, http.MethodGet, "/")
	if rec.Code != http.StatusOK {
		t.Fatalf("GET / = %d, want 200", rec.Code)
	}
	if ct := rec.Header().Get("Content-Type"); !strings.HasPrefix(ct, "text/html") {
		t.Fatalf("Content-Type = %q", ct)
	}
	body := rec.Body.String()
	for _, want := range []string{`lang="el"`, `href="https://carpool.example/get"`, "Θράκη", "iPhone"} {
		if !strings.Contains(body, want) {
			t.Errorf("landing page lacks %q", want)
		}
	}
	// The web build is gone: nothing may still point at it.
	if strings.Contains(body, `href="/app`) || strings.Contains(body, "browser") {
		t.Error("landing page still offers the web app")
	}
	csp := rec.Header().Get("Content-Security-Policy")
	if !strings.Contains(csp, "default-src 'none'") || !strings.Contains(csp, "frame-ancestors 'none'") {
		t.Errorf("CSP = %q, want a locked-down policy", csp)
	}

	if rec := get(t, h, http.MethodHead, "/"); rec.Code != http.StatusOK {
		t.Errorf("HEAD / = %d, want 200", rec.Code)
	}
}

// An install link that is not https is not offered.
func TestLandingPageRefusesAPlainInstallLink(t *testing.T) {
	h := NewRouter(Deps{Ready: ready, InstallURL: "http://not-https.example/get"})

	body := get(t, h, http.MethodGet, "/").Body.String()
	if strings.Contains(body, "not-https.example") {
		t.Error("offers an install link that is not https")
	}
}

func TestUnknownPathsStayJSON404(t *testing.T) {
	h := NewRouter(Deps{Ready: ready})
	rec := get(t, h, http.MethodGet, "/nope")
	if rec.Code != http.StatusNotFound || !strings.Contains(rec.Body.String(), `"not_found"`) {
		t.Fatalf("GET /nope = %d %s", rec.Code, rec.Body.String())
	}
}

// The web build under /app is gone, but its addresses live on in chats and
// home screens. A shared route goes to its public page, everything else to the
// front page. 302, not 301: a browser keeps a 301 for good, and a rollback
// would never reach it.
func TestOldWebAppAddressesRedirect(t *testing.T) {
	h := NewRouter(Deps{Ready: ready})
	for path, want := range map[string]string{
		"/app":               "/",
		"/app/":              "/",
		"/app/phone":         "/",
		"/app/trip/123":      "/",
		"/app/r/abc_DEF-1":   "/r/abc_DEF-1",
		"/app/r/abc_DEF-1/":  "/",
		"/app/r/":            "/",
		"/app/r/a%3Fb":       "/r/a%3Fb",
		"/app//evil.example": "/",
	} {
		for _, method := range []string{http.MethodGet, http.MethodHead} {
			rec := get(t, h, method, path)
			if rec.Code != http.StatusFound || rec.Header().Get("Location") != want {
				t.Errorf("%s %s = %d %q, want 302 %q", method, path, rec.Code, rec.Header().Get("Location"), want)
			}
		}
	}
}
