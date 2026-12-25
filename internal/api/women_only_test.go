package api_test

import (
	"net/http"
	"testing"
)

func TestWomenDriversOnlyIsASettingForWomen(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000821", "Νίκη")
	patch := func(body map[string]any) (int, string, bool) {
		rec := h.do(http.MethodPatch, "/v1/me", body, token)
		var me struct {
			WomenOnly bool `json:"women_only"`
		}
		if rec.Code == http.StatusOK {
			h.decode(rec, &me)
		}
		return rec.Code, h.errorCode(rec), me.WomenOnly
	}

	if code, err, _ := patch(map[string]any{"women_only": true}); code != 400 || err != "women_only_needs_female" {
		t.Fatalf("no gender set: %d %s", code, err)
	}
	if code, err, _ := patch(map[string]any{"gender": "male", "women_only": true}); code != 400 || err != "women_only_needs_female" {
		t.Fatalf("male: %d %s", code, err)
	}
	if code, err, _ := patch(map[string]any{"gender": "x"}); code != 400 || err != "invalid_gender" {
		t.Fatalf("unknown gender: %d %s", code, err)
	}
	if code, _, on := patch(map[string]any{"gender": "female", "women_only": true}); code != 200 || !on {
		t.Fatalf("female: %d on=%v", code, on)
	}
	// Changing the gender away turns it off rather than leaving a setting the
	// matcher would apply to somebody it does not describe.
	if code, _, on := patch(map[string]any{"gender": "other"}); code != 200 || on {
		t.Fatalf("after changing gender: %d on=%v", code, on)
	}
}

func TestNonBinaryWomenOnlyPreference(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000822", "Νίκη")
	patch := func(body map[string]any) (int, bool, bool) {
		rec := h.do(http.MethodPatch, "/v1/me", body, token)
		var me struct {
			WomenOnly   bool `json:"women_only"`
			WomenOnlyNB bool `json:"women_only_nb"`
		}
		if rec.Code == http.StatusOK {
			h.decode(rec, &me)
		}
		return rec.Code, me.WomenOnly, me.WomenOnlyNB
	}
	if code, on, nb := patch(map[string]any{"gender": "non_binary", "women_only": false, "women_only_nb": false}); code != 200 || on || nb {
		t.Fatalf("plain non-binary profile: code=%d women_only=%v women_only_nb=%v", code, on, nb)
	}
	if code, on, nb := patch(map[string]any{"gender": "non_binary", "women_only": true, "women_only_nb": true}); code != 200 || !on || !nb {
		t.Fatalf("non-binary and women-only: code=%d women_only=%v women_only_nb=%v", code, on, nb)
	}
	if code, on, nb := patch(map[string]any{"women_only": false, "women_only_nb": false}); code != 200 || on || nb {
		t.Fatalf("turning both settings off: code=%d women_only=%v women_only_nb=%v", code, on, nb)
	}
}

// "και non-binary" is a woman's choice too, and it widens who she accepts.
func TestAWomanMayAcceptNonBinaryPeopleToo(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000823", "Νίκη")
	rec := h.do(http.MethodPatch, "/v1/me", map[string]any{"gender": "female", "women_only": true, "women_only_nb": true}, token)
	var me struct {
		NB bool `json:"women_only_nb"`
	}
	if rec.Code != 200 {
		t.Fatalf("a woman accepting non-binary people: %d %s", rec.Code, rec.Body.String())
	}
	h.decode(rec, &me)
	if !me.NB {
		t.Fatalf("the choice was not kept: %s", rec.Body.String())
	}
}
