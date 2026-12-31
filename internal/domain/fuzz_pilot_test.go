package domain

import (
	"math"
	"testing"
)

func FuzzHasContactDetails(f *testing.F) {
	f.Add("")
	f.Add("Καλημέρα, ξεκινάω από Αθήνα για Θεσσαλονίκη στις 08:00.")
	f.Add("τηλ 694 123 4567")
	f.Add("6\u200b9\u200b4\u200b1234567")
	f.Add("giannis at gmail dot com")
	f.Add("https://example.gr/profile")
	f.Add("Κόστος 69,50€ για 2026")

	f.Fuzz(func(t *testing.T, text string) {
		found, kind := HasContactDetails(text)
		if found && kind == ContactNone {
			t.Fatalf("found=true with ContactNone for %q", text)
		}
		if !found && kind != ContactNone {
			t.Fatalf("found=false with kind=%q for %q", kind, text)
		}
		switch kind {
		case ContactNone, ContactEmail, ContactPhone, ContactLink, ContactHandle:
		default:
			t.Fatalf("unexpected ContactKind %q for %q", kind, text)
		}
	})
}

func FuzzSuggestedPriceNoProfitInvariant(f *testing.F) {
	f.Add(150.0, 7.5, 1.85, 1.15, 5.0, 3, 1.0, 0)
	f.Add(0.0, 7.0, 1.80, 1.0, 0.0, 1, 0.5, 0)
	f.Add(500.0, 12.0, 2.20, 1.3, 10.0, 4, 0.8, 250)
	f.Add(-10.0, 6.0, 1.9, 1.0, 5.0, 2, 1.0, -50)

	f.Fuzz(func(t *testing.T, tripKm, consumption, fuelPrice, wear, freeBelow float64, seats int, share float64, tolls int) {
		if math.IsNaN(tripKm) || math.IsInf(tripKm, 0) ||
			math.IsNaN(consumption) || math.IsInf(consumption, 0) ||
			math.IsNaN(fuelPrice) || math.IsInf(fuelPrice, 0) ||
			math.IsNaN(wear) || math.IsInf(wear, 0) ||
			math.IsNaN(freeBelow) || math.IsInf(freeBelow, 0) ||
			math.IsNaN(share) || math.IsInf(share, 0) {
			return
		}
		// Bound to plausible realistic magnitudes to avoid int overflow on absurd floats.
		if tripKm < -1e4 || tripKm > 1e4 || consumption < -100 || consumption > 100 ||
			fuelPrice < -100 || fuelPrice > 100 || wear < -10 || wear > 10 ||
			seats < -10 || seats > 10 || tolls < -1e5 || tolls > 1e5 {
			return
		}

		in := PricingInputs{
			TripKm:                   tripKm,
			FuelConsumptionLPer100Km: consumption,
			FuelPriceEUR:             fuelPrice,
			WearFactor:               wear,
			FreeBelowKm:              freeBelow,
			OfferedSeats:             seats,
			Mode:                     PricingFormula,
			ContributionShare:        share,
			TollShareCents:           tolls,
		}
		cents, basis := SuggestedPrice(in)
		if cents != basis.SeatPriceCents {
			t.Fatalf("receipt drift: cents=%d != basis.SeatPriceCents=%d", cents, basis.SeatPriceCents)
		}
		if cents < 0 {
			t.Fatalf("negative price %d for %+v", cents, in)
		}
		// Core legal no-profit invariant: without tolls, total collected across all
		// offered seats must never exceed the computed trip cost.
		if seats >= 1 && tolls == 0 && basis.CostEUR >= 0 && share >= 0 && share <= 1 {
			collectedEUR := float64(cents*seats) / 100.0
			if collectedEUR > basis.CostEUR+1e-6 {
				t.Fatalf("no-profit invariant violated: collected=%.2f > cost=%.2f (in=%+v, basis=%+v)",
					collectedEUR, basis.CostEUR, in, basis)
			}
		}
	})
}
