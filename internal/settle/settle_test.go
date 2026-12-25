package settle

import (
	"testing"

	"carpool/internal/tolls"
)

// The example of specs/IDEAS.md §6: a 12.60 € trip of 100 km.
func rider(from, to float64, capCents int) Rider {
	return Rider{From: from, To: to, Seats: 1, CentsPerM: 1260.0 / 100000, CapCents: capCents}
}

func TestEverybodyAboardSharesTheRoadWithTheDriver(t *testing.T) {
	for passengers, want := range map[int]int{1: 600, 2: 400, 3: 300} {
		var riders []Rider
		for range passengers {
			riders = append(riders, rider(0, 100000, 600))
		}
		bills, err := Split(riders, nil)
		if err != nil {
			t.Fatal(err)
		}
		for _, b := range bills {
			if b.FinalCents != want || b.Passengers != passengers {
				t.Errorf("%d aboard: %+v, want %d", passengers, b, want)
			}
		}
	}
}

func TestOnlyTheStretchSharedIsShared(t *testing.T) {
	// The second rides the last half: the first pays 6,30/2 alone + 6,30/3.
	bills, err := Split([]Rider{rider(0, 100000, 600), rider(50000, 100000, 300)}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if bills[0].FinalCents != 500 || bills[1].FinalCents != 200 {
		t.Errorf("bills = %+v", bills)
	}
}

func TestNobodyPaysAboveTheCeiling(t *testing.T) {
	bills, err := Split([]Rider{rider(0, 100000, 450)}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if bills[0].FinalCents != 450 || bills[0].SplitCents != 600 {
		t.Errorf("bill = %+v", bills[0])
	}
}

func TestTwoSeatsCountAsTwoPeople(t *testing.T) {
	r := rider(0, 100000, 400)
	r.Seats = 2
	bills, err := Split([]Rider{r}, []tolls.Gate{{MetresAlong: 10, Cents: 300}})
	if err != nil {
		t.Fatal(err)
	}
	if bills[0].FuelCents != 400 || bills[0].TollCents != 100 || bills[0].FinalCents != 400 {
		t.Errorf("bill = %+v", bills[0])
	}
}

// Whatever the stretches, the passengers together never cover the whole cost.
func TestTheDriverNeverComesOutAhead(t *testing.T) {
	riders := []Rider{rider(0, 70000, 99999), rider(20000, 100000, 99999), rider(20000, 30000, 99999)}
	bills, err := Split(riders, nil)
	if err != nil {
		t.Fatal(err)
	}
	total := 0
	for _, b := range bills {
		total += b.FinalCents
	}
	if total >= 1260 {
		t.Errorf("passengers paid %d of 1260", total)
	}
}
