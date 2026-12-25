// Package plates answers what the vehicle registry holds about a licence plate.
//
// One interface, two implementations: a mock, and the public opencar registry
// (https://opencar.data.gov.gr/docs). Neither hands on the VIN or the mileage.
package plates

import (
	"context"
	"errors"
	"strings"
	"unicode"
)

var (
	// ErrBadPlate means the text is not a Greek plate number.
	ErrBadPlate = errors.New("plates: that is not a plate number")
	// ErrNotFound means the registry has no such vehicle.
	ErrNotFound = errors.New("plates: no vehicle with that plate")
	// ErrUnavailable means the registry could not answer now.
	ErrUnavailable = errors.New("plates: the registry is not answering")
)

// Car is what is kept of a registry answer. A nil field is one the registry did
// not give.
type Car struct {
	Make      string  `json:"make"`
	Model     *string `json:"model"`
	EngineCC  *int    `json:"engine_cc"`
	Colour    *string `json:"colour"`
	FirstYear *int    `json:"first_year"`
	Insured   *bool   `json:"insured"`
	// KTEOUntil is a date, YYYY-MM-DD.
	KTEOUntil *string `json:"kteo_until"`
}

// Lookup asks the registry. The plate is already normalised.
type Lookup interface {
	Lookup(ctx context.Context, plate string) (Car, error)
}

// latin maps the Latin letters a Greek plate can be typed with onto the Greek
// ones it carries, so that one car is one cache row.
var latin = map[rune]rune{
	'A': 'Α', 'B': 'Β', 'E': 'Ε', 'Z': 'Ζ', 'H': 'Η', 'I': 'Ι', 'K': 'Κ', 'M': 'Μ',
	'N': 'Ν', 'O': 'Ο', 'P': 'Ρ', 'T': 'Τ', 'Y': 'Υ', 'X': 'Χ',
}

// Normalise returns the plate in capitals without spaces or dashes: two or
// three letters and one to four digits.
func Normalise(s string) (string, error) {
	var b strings.Builder
	var letters, digits int
	for _, r := range strings.ToUpper(s) {
		switch {
		case r == ' ' || r == '-':
			continue
		case r >= '0' && r <= '9':
			digits++
		case unicode.IsLetter(r) && digits == 0:
			if g, ok := latin[r]; ok {
				r = g
			}
			if r < 'Α' || r > 'Ω' {
				return "", ErrBadPlate
			}
			letters++
		default:
			return "", ErrBadPlate
		}
		b.WriteRune(r)
	}
	if letters < 2 || letters > 3 || digits < 1 || digits > 4 {
		return "", ErrBadPlate
	}
	return b.String(), nil
}
