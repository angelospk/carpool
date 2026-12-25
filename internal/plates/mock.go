package plates

import (
	"context"
	"errors"
	"strings"
)

// Mock invents the same car for every plate, except that a plate whose digits
// are 0000 does not exist.
//
// TODO(real-service): set OPENCAR_URL so that the real registry is asked.
type Mock struct{}

// NewMock refuses to start where fake services are not allowed; see
// config.MocksAllowed.
func NewMock(allowed bool) (Mock, error) {
	if !allowed {
		return Mock{}, errors.New("plates: the mock registry needs ALLOW_MOCK_SERVICES=true")
	}
	return Mock{}, nil
}

// Lookup implements Lookup.
func (Mock) Lookup(_ context.Context, plate string) (Car, error) {
	if strings.HasSuffix(plate, "0000") {
		return Car{}, ErrNotFound
	}
	model, colour, kteo := "Yaris", "ΚΟΚΚΙΝΟ", "2027-06-15"
	cc, year, insured := 998, 2019, true
	return Car{Make: "Toyota", Model: &model, EngineCC: &cc, Colour: &colour,
		FirstYear: &year, Insured: &insured, KTEOUntil: &kteo}, nil
}
