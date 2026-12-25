package guest

import (
	"strings"
	"testing"
)

func TestCodeIsFourDigitsAndStable(t *testing.T) {
	for range 500 {
		token, err := NewToken()
		if err != nil {
			t.Fatal(err)
		}
		code := Code(token)
		if len(code) != 4 || strings.Trim(code, "0123456789") != "" || code != Code(token) || !tokenShape.MatchString(token) {
			t.Fatalf("token %q code %q", token, code)
		}
	}
}

func TestPhoneAsPeopleTypeIt(t *testing.T) {
	for in, want := range map[string]string{
		"690 000 0002": "+306900000002", "+30 690-000-0002": "+306900000002",
		"00306900000002": "+306900000002", "+447700900123": "+447700900123",
	} {
		if got, ok := Phone(in); !ok || got != want {
			t.Errorf("Phone(%q) = %q %v", in, got, ok)
		}
	}
	for _, in := range []string{"", "12345", "+0306900000002", "69000000021234567", "69x0000002"} {
		if _, ok := Phone(in); ok {
			t.Errorf("Phone(%q) accepted", in)
		}
	}
}

func TestPosterCarriesAQR(t *testing.T) {
	svg, err := Poster("Φέρες <ΚΤΕΛ>", "https://carpool.test/s/feres")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(svg, "Φέρες &lt;ΚΤΕΛ&gt;") || !strings.Contains(svg, "h1v1h-1z") {
		t.Fatal(svg[:200])
	}
}
