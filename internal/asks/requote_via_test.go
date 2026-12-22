package asks

import (
	"testing"

	"carpool/internal/geo"
	"carpool/internal/match"
)

func TestBookedPartiesIgnoresStopVia(t *testing.T) {
	stops := []match.Stop{
		{Point: geo.Point{Lon: 25.85, Lat: 40.85}, Kind: match.StopPickup, PartyID: "p1"},
		{Point: geo.Point{Lon: 25.90, Lat: 40.95}, Kind: match.StopVia},
		{Point: geo.Point{Lon: 25.95, Lat: 40.85}, Kind: match.StopDropoff, PartyID: "p1"},
		{Point: geo.Point{Lon: 25.97, Lat: 40.88}, Kind: match.StopVia},
	}
	if got := bookedParties(stops); got != 1 {
		t.Fatalf("bookedParties = %d, want 1", got)
	}
	if got := bookedParties([]match.Stop{{Point: geo.Point{Lon: 25.90, Lat: 40.95}, Kind: match.StopVia}}); got != 0 {
		t.Fatalf("bookedParties(via only) = %d, want 0", got)
	}
}
