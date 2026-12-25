package guest

import (
	"regexp"
	"testing"
)

func TestRandomCodeIsExactlyFourDigits(t *testing.T) {
	pattern := regexp.MustCompile(`^[0-9]{4}$`)
	for i := 0; i < 2000; i++ {
		code, err := randomCode()
		if err != nil {
			t.Fatal(err)
		}
		if !pattern.MatchString(code) {
			t.Fatalf("code %q is not four digits", code)
		}
	}
}
