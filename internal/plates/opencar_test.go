package plates

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestTheMockRefusesProduction(t *testing.T) {
	if _, err := NewMock(false); err == nil {
		t.Fatal("the mock started without permission")
	}
}

func TestNormalise(t *testing.T) {
	for in, want := range map[string]string{"ebk-4821": "ΕΒΚ4821", "ΕΒΚ 4821": "ΕΒΚ4821", "ab1": "ΑΒ1"} {
		if got, err := Normalise(in); got != want || err != nil {
			t.Errorf("%q = %q %v", in, got, err)
		}
	}
	for _, in := range []string{"", "1234", "ABCD123", "AB12345", "AB", "12AB", "ΑΒ١٢", "QW12"} {
		if _, err := Normalise(in); err == nil {
			t.Errorf("%q was accepted", in)
		}
	}
}

func TestOpencarReadsTheRegistryAndSpacesItsCalls(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/v1/vehicles/ΑΒΓ1":
			_, _ = w.Write([]byte(`{"plate":"ΑΒΓ1","make":"TOYOTA","model":null,"engine_cc":998,"color":"ΛΕΥΚΟ",
				"first_registration_date":"2019-03-02","kteo_next_due":"2027-06-15","is_insured":"Ναι",
				"chassis_number":"VIN","odometer_km":5}`))
		case "/api/v1/vehicles/ΑΒΓ2":
			w.WriteHeader(http.StatusNotFound)
		default:
			w.WriteHeader(http.StatusTooManyRequests)
		}
	}))
	defer srv.Close()
	o, ctx := NewOpencar(srv.URL+"/"), context.Background()

	start := time.Now()
	car, err := o.Lookup(ctx, "ΑΒΓ1")
	if err != nil || car.Make != "TOYOTA" || car.Model != nil || *car.FirstYear != 2019 || !*car.Insured || *car.KTEOUntil != "2027-06-15" {
		t.Fatalf("car = %+v, %v", car, err)
	}
	if _, err := o.Lookup(ctx, "ΑΒΓ2"); !errors.Is(err, ErrNotFound) {
		t.Errorf("err = %v", err)
	}
	if took := time.Since(start); took < spacing {
		t.Errorf("two calls in %v", took)
	}
	if _, err := o.Lookup(ctx, "ΑΒΓ3"); !errors.Is(err, ErrUnavailable) {
		t.Errorf("err = %v", err)
	}
}
