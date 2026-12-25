package api_test

import (
	"net/http"
	"strings"
	"testing"
)

func TestAGroupLinkShowsTheCodeAndOpensTheApp(t *testing.T) {
	h := newHarness(t)
	rec := h.do(http.MethodGet, "/j/ACDE3467", nil, "")
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d", rec.Code)
	}
	for _, want := range []string{"ACDE3467", `href="carpool://j/ACDE3467"`} {
		if !strings.Contains(rec.Body.String(), want) {
			t.Errorf("the page lacks %q", want)
		}
	}
	if rec := h.do(http.MethodGet, "/j/a%22b%3Cc", nil, ""); rec.Code != http.StatusNotFound {
		t.Errorf("a code that is not one: status %d", rec.Code)
	}
}
