package api

import (
	"net/http/httptest"
	"testing"
)

func TestGuestRequestIPUsesConnectionOrTrustedProxy(t *testing.T) {
	r := httptest.NewRequest("GET", "/", nil)
	r.RemoteAddr = "192.0.2.10:4321"
	if got := requestIP(r); got != "192.0.2.10" {
		t.Fatalf("got %q", got)
	}
	r.Header.Set("X-Forwarded-For", "198.51.100.8")
	if got := requestIP(r); got != "192.0.2.10" {
		t.Fatalf("untrusted forwarded address used: %q", got)
	}
	r.Header.Set("X-Real-IP", "198.51.100.8")
	if got := requestIP(r); got != "198.51.100.8" {
		t.Fatalf("trusted proxy address not used: %q", got)
	}
}
