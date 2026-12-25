package domain

import "math"

// priceStepCents is the rounding granularity of the suggested contribution:
// 0.50 €. Prices are computed and stored in integer cents so that repeated
// arithmetic cannot accumulate binary-float error.
const priceStepCents = 50

// PricingMode is the driver's cost-sharing preference for a route.
type PricingMode string

const (
	// PricingFormula suggests a contribution from the fuel formula.
	PricingFormula PricingMode = "formula"
	// PricingFreeContribution is pay-what-you-want: no figure is suggested.
	PricingFreeContribution PricingMode = "free_contribution"
	// PricingFree means the driver asks for nothing.
	PricingFree PricingMode = "free"
)

// TripKmSource names where the distance in a receipt came from.
type TripKmSource string

const (
	// TripKmDriverRoute is the distance along the driver's own route between
	// the points this passenger's stops project onto: MATCHING.md's Ro' → Rd'.
	// It is what the car actually drives with them aboard, and it deliberately
	// excludes the detour out to fetch them, which is the driver's own budget
	// to spend and not the passenger's to pay for.
	TripKmDriverRoute TripKmSource = "driver_route"
	// TripKmStraightLine is the line between the passenger's own two points,
	// with no road in it. Nothing produces it any more. It is here because
	// every receipt written before version 3 was made of it, and a figure whose
	// provenance is unrecorded is a figure nobody can argue with later.
	TripKmStraightLine TripKmSource = "straight_line"
)

// PricingInputs are the values the suggested-contribution formula needs.
type PricingInputs struct {
	TripKm                   float64
	FuelConsumptionLPer100Km float64
	FuelPriceEUR             float64
	WearFactor               float64
	FreeBelowKm              float64

	// PartySeats is how many seats this passenger's booking takes. The price
	// is the ceiling: what each of those seats pays if nobody else gets in.
	// The bill worked out on arrival (internal/settle) only ever goes down.
	PartySeats int

	// OwnPriceCents is a driver's own figure per seat. It caps the suggestion
	// and can never raise it. Zero: no figure of their own.
	OwnPriceCents int

	Mode PricingMode

	// TripKmSource says how TripKm was arrived at, and travels into the receipt
	// for the same reason ConsumptionSource does: the figure freezes into a
	// booking and has to stay explicable afterwards.
	TripKmSource TripKmSource

	// ContributionShare is how much of the computed cost share this driver
	// actually asks for, between zero (exclusive) and one.
	//
	// The app computes the ceiling; the driver decides where under it they sit.
	// That distinction is the point: an app that sets the figure is influencing
	// the price, and one that caps it is preventing a profit. Our own terms
	// already call the contribution a private arrangement between the two
	// people — this is what makes that true.
	//
	// Zero is not "ask nothing", because PricingFree already says that. A zero
	// here is a caller that forgot the field, and it is read as one: see
	// shareOf.
	ContributionShare float64

	// ConsumptionSource names where FuelConsumptionLPer100Km came from — a
	// dataset match, the CO2 on the car's registration document, or a floor for
	// its class. It changes nothing about the arithmetic and everything about
	// how firm the answer is, so it travels with it. See internal/vehicles.
	ConsumptionSource string

	// Fuel is what the car burns, which decides which pump price applies.
	Fuel string
	// RegionName is the prefecture the trip starts in, and PriceIsRegional
	// says whether its figure was looked up there or is the national one
	// standing in. A contribution built on a national average must not read
	// back a year later as though somebody had checked the pump in Ρόδο.
	RegionName      string
	PriceIsRegional bool
	PriceSource     string

	// TollShareCents is this passenger's share of the motorway barriers they
	// will actually be in the car for, already divided among the people aboard
	// at each one — see internal/tolls. Zero when the route passes none.
	TollShareCents int
}

// SuggestedPriceCents computes the most one seat of this booking can cost, in
// cents:
//
//	cost    = fuel_consumption/100 × fuel_price × trip_km × wear_factor
//	per_pax = floor(cost / (party_seats + 1), 0.50 €) + toll_share
//
// The divisor is the people known to be in the car: this booking's seats and
// the driver. It is a ceiling, not the bill. The bill is worked out once, on
// arrival, each stretch of road shared among whoever was aboard for it
// (internal/settle), and it can only be lower.
//
// That order matters. It used to quote cost/2 to the first passenger, cost/3 to
// the second and cost/4 to the third and charge exactly that: on a 12.60 € trip
// the three figures came to 16.00 €, 27% over cost. A bill worked out once, at
// the end, over everybody who travelled, always leaves the driver one share:
// Άρθρο 18 ν. 1903/1990, as amended by άρθρο 36 ν. 4663/2020, penalises the
// driver of a private car carrying passengers με κόμιστρο, and what separates a
// fare from a shared cost is not defined anywhere, so the driver's best answer
// is that they did not come out ahead. docs/pricing.md has the details; it is a
// risk control, not a safe harbour.
//
// A trip at or below the driver's free-below threshold, or any non-formula
// pricing mode, suggests nothing but the tolls (formula) or nothing at all.
//
// This is a suggestion shown to both sides, never an enforced fare.
func SuggestedPriceCents(in PricingInputs) int {
	cents, _ := SuggestedPrice(in)
	return cents
}

// BasisVersion identifies the formula a recorded price was produced by.
//
// Bump it whenever the arithmetic changes. Without it, a basis from before a
// change replays through the new formula and disagrees with the price sitting
// next to it, and there is no way to tell that from a bug.
// Version 2 records what the price was for and where it came from: the fuel,
// the prefecture the trip started in, and whether the figure was looked up
// there or is the national one standing in. A version 1 receipt was built from
// the driver's home region and one price for every fuel, which is a different
// question answered, not the same question answered less precisely.
//
// Version 3 changes trip_km itself. Up to version 2 it was the straight line
// between the passenger's own two points; from here it is the distance along
// the driver's route between where they get in and where they get out, which
// is what MATCHING.md always said and what the car actually drives. Usually it
// is the larger of the two and often much larger, but not always: stops on
// opposite sides of a route are further apart in a straight line than the arc
// between the points they sit on. Either way a version 2 receipt replayed
// through this formula disagrees with the price beside it, which is exactly
// what the version is for.
// Version 4 changes the divisor: from every published seat plus the driver to
// this booking's seats plus the driver, because the figure became a ceiling.
const BasisVersion = 4

// Basis is the receipt: every input the formula used, plus what it produced.
//
// It is stored as jsonb next to the price so that a booking stays explicable
// after the driver changes car, the vehicle dataset is refreshed and the
// region's fuel price is edited — all of which will happen, and none of which
// should change what somebody paid in March.
type Basis struct {
	Version int `json:"v"`

	ConsumptionLPer100Km float64 `json:"consumption_l_100km"`
	ConsumptionSource    string  `json:"consumption_source,omitempty"`
	FuelPriceEUR         float64 `json:"fuel_price_eur"`
	// ContributionShare is how much of the computed share the driver asked for.
	// One means all of it, which is what every route published before drivers
	// could choose was implicitly asking.
	ContributionShare float64 `json:"contribution_share,omitempty"`
	// What the price was for and where it came from. Every one of these moves
	// under a booking that has already happened — the driver changes car, a
	// prefecture gets its own figure, the national number is corrected — which
	// is the whole reason the receipt is frozen rather than recomputed.
	Fuel            string  `json:"fuel,omitempty"`
	RegionName      string  `json:"region_name,omitempty"`
	PriceIsRegional bool    `json:"price_is_regional,omitempty"`
	PriceSource     string  `json:"price_source,omitempty"`
	TripKm          float64 `json:"trip_km"`
	// TripKmSource is how that distance was measured. Absent on a receipt
	// written before version 3, and absent means the straight line: see
	// TripKmStraightLine.
	TripKmSource TripKmSource `json:"trip_km_source,omitempty"`
	WearFactor   float64      `json:"wear_factor"`
	// OfferedSeats is the divisor of receipts before version 4.
	OfferedSeats   int     `json:"offered_seats,omitempty"`
	PartySeats     int     `json:"party_seats,omitempty"`
	OwnPriceCents  int     `json:"own_price_cents,omitempty"`
	FreeBelowKm    float64 `json:"free_below_km"`
	TollShareCents int     `json:"toll_share_cents"`
	Mode           string  `json:"mode"`

	// CostEUR is the whole trip before it was divided or rounded. It is the
	// number the no-profit argument is about, and reading it back should not
	// require redoing the multiplication.
	CostEUR float64 `json:"cost_eur"`
	// SeatPriceCents is what was actually asked, tolls included.
	SeatPriceCents int `json:"seat_price_cents"`
}

// SuggestedPrice computes the contribution and the receipt for it together, so
// that the two cannot drift: there is one multiplication, and the record is
// made of the same values that produced the answer.
func SuggestedPrice(in PricingInputs) (int, Basis) {
	basis := Basis{
		Version:              BasisVersion,
		ConsumptionLPer100Km: in.FuelConsumptionLPer100Km,
		ConsumptionSource:    in.ConsumptionSource,
		FuelPriceEUR:         in.FuelPriceEUR,
		Fuel:                 in.Fuel,
		RegionName:           in.RegionName,
		PriceIsRegional:      in.PriceIsRegional,
		PriceSource:          in.PriceSource,
		TripKm:               in.TripKm,
		TripKmSource:         in.TripKmSource,
		WearFactor:           in.WearFactor,
		PartySeats:           in.PartySeats,
		OwnPriceCents:        in.OwnPriceCents,
		FreeBelowKm:          in.FreeBelowKm,
		ContributionShare:    shareOf(in),
		TollShareCents:       in.TollShareCents,
		Mode:                 string(in.Mode),
	}
	cents := suggest(in, &basis)
	basis.SeatPriceCents = cents
	return cents, basis
}

func suggest(in PricingInputs, basis *Basis) int {
	// The cost is recorded whatever the mode: a driver who says "give what you
	// want" still has a trip that cost something, and the passenger is shown it.
	if in.TripKm > 0 {
		basis.CostEUR = in.FuelConsumptionLPer100Km / 100 * in.FuelPriceEUR * in.TripKm * in.WearFactor
	}
	if in.Mode != PricingFormula {
		return 0
	}

	// Tolls are added outside the fuel rounding, and outside the free-below
	// waiver. The fuel share is an estimate of wear and consumption, and a
	// driver may reasonably waive it on a short hop; a barrier is cash they
	// handed over on that hop, and rounding it to the nearest 50 cents would
	// make an exact number approximate for no reason.
	if in.TripKm <= in.FreeBelowKm || in.TripKm <= 0 || in.PartySeats <= 0 {
		return capped(in.TollShareCents, in.OwnPriceCents)
	}

	perPax := basis.CostEUR / float64(in.PartySeats+1) * shareOf(in)

	// Two separate steps, and the order matters.
	//
	// First settle on a whole number of cents, because the division above is
	// binary floating point and a share that is exactly 1.00 € arrives as
	// 0.9999999. Flooring that directly would drop a euro trip to 0.50 €.
	//
	// Then floor to the step. Floor, not nearest: rounding can only ever move
	// money towards the passenger.
	cents := math.Round(perPax * 100)
	rounded := math.Floor(cents/priceStepCents) * priceStepCents
	if rounded < 0 {
		rounded = 0
	}
	return capped(int(rounded)+in.TollShareCents, in.OwnPriceCents)
}

// capped is cents, or the driver's own figure when that is lower.
func capped(cents, own int) int {
	if own > 0 && own < cents {
		return own
	}
	return cents
}

// shareOf reads the driver's chosen fraction, defaulting a missing one to all
// of it.
//
// All of it, rather than none, because that is what every route published
// before drivers could choose was implicitly asking for — and because the
// alternative default would have a forgotten field silently publish a route
// that asks for nothing, which is the same landmine the detour budget had.
// Anything outside (0, 1] is a caller that got it wrong, and is read the same
// way: the figure the app would have produced on its own. NaN is named
// separately because it slips through a range check — it is neither <= 0 nor
// > 1 — and would turn the whole price into a NaN, whose conversion to an int
// is undefined in Go and lands on a huge negative number.
func shareOf(in PricingInputs) float64 {
	if math.IsNaN(in.ContributionShare) {
		return 1
	}
	if in.ContributionShare <= 0 || in.ContributionShare > 1 {
		return 1
	}
	return in.ContributionShare
}
