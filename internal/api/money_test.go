package api_test

import (
	"net/http"
	"testing"
)

type moneyTrip struct {
	PriceEUR float64  `json:"price_eur"`
	Final    *float64 `json:"final_price_eur"`
	Bill     *struct {
		Passengers int `json:"passengers"`
		CapCents   int `json:"cap_cents"`
	} `json:"final_breakdown"`
	Driver struct {
		Revolut *string `json:"revolut_tag"`
		Iris    *string `json:"iris_phone"`
	} `json:"driver"`
}

// Confirming the ride works out the bill, never above what was agreed, and the
// driver's payment details reach their passengers and nobody else.
func TestArrivalWorksOutTheBill(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occurrence := h.bookedTrip(t)
	rec := h.do(http.MethodPut, "/v1/me/payment",
		map[string]any{"revolut_tag": "@Nikos1", "iris_phone": "+30 690 000 0001"}, driver)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("payment: %d %s", rec.Code, rec.Body.String())
	}
	h.mustExec(`UPDATE bookings SET pricing_basis =
		'{"v":4,"cost_eur":12.6,"trip_km":17,"free_below_km":5,"mode":"formula","party_seats":1}'`)
	h.departed()
	if rec := h.do(http.MethodPost, "/v1/trips/"+occurrence.String()+"/confirm", nil, passenger); rec.Code != http.StatusNoContent {
		t.Fatalf("confirm: %d %s", rec.Code, rec.Body.String())
	}

	var mine moneyTrip
	h.decode(h.do(http.MethodGet, "/v1/trips/"+occurrence.String(), nil, passenger), &mine)
	// The seeded ceiling is 2.50; the split of 12.60 over two would be more.
	if mine.Final == nil || *mine.Final != 2.5 || mine.Bill == nil || mine.Bill.Passengers != 1 {
		t.Fatalf("bill: %+v", mine)
	}
	if mine.Driver.Revolut == nil || *mine.Driver.Revolut != "nikos1" || *mine.Driver.Iris != "6900000001" {
		t.Fatalf("payment to the passenger: %+v", mine.Driver)
	}
	var theirs moneyTrip
	h.decode(h.do(http.MethodGet, "/v1/trips/"+occurrence.String(), nil, driver), &theirs)
	if theirs.Driver.Revolut != nil {
		t.Fatalf("the driver is not told their own: %+v", theirs.Driver)
	}
}

// Ratings open together: not the day they are written, even when both have.
func TestRatingsOpenTogetherAndNeverTheSameDay(t *testing.T) {
	h := newHarness(t)
	driver, passenger, occurrence := h.bookedTrip(t)
	h.departed()
	for _, token := range []string{driver, passenger} {
		if rec := h.do(http.MethodPost, "/v1/trips/"+occurrence.String()+"/confirm", nil, token); rec.Code != http.StatusNoContent {
			t.Fatalf("confirm: %d %s", rec.Code, rec.Body.String())
		}
	}
	rate := func(token string) {
		t.Helper()
		rec := h.do(http.MethodPost, "/v1/trips/"+occurrence.String()+"/rate",
			map[string]any{"stars": 5, "tags": []string{"Στην ώρα του", "Ησυχία"}}, token)
		if rec.Code != http.StatusCreated {
			t.Fatalf("rate: %d %s", rec.Code, rec.Body.String())
		}
	}
	visible := func() (n int) {
		h.mustQuery(`SELECT count(*) FROM visible_ratings`, &n)
		return n
	}
	rate(passenger)
	if visible() != 0 {
		t.Fatal("one side's rating shows before the other wrote")
	}
	rate(driver)
	if visible() != 0 {
		t.Fatal("both wrote today and it shows today")
	}
	h.mustExec(`UPDATE ratings SET created_at = now() - interval '2 days'`)
	if visible() != 2 {
		t.Fatalf("both wrote two days ago: %d visible", visible())
	}
	h.mustExec(`DELETE FROM ratings WHERE rater_id = (SELECT id FROM users WHERE phone = '+306900000031')`)
	if visible() != 0 {
		t.Fatal("one side alone shows before a week")
	}
	h.mustExec(`UPDATE ratings SET created_at = now() - interval '8 days'`)
	if visible() != 1 {
		t.Fatal("after a week it shows")
	}
}

// A passenger who gives no money, or too little, is never offered a car that
// asks for more.
func TestTheBudgetHidesDearerCars(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	cars := func(extra map[string]any) int { return len(h.search(t, passenger, extra).Options) }
	// A thirsty car, so the road costs more than the figures below.
	h.mustExec(`UPDATE vehicles SET consumption_l_100km = 30`)
	h.mustExec(`UPDATE driver_profiles SET free_below_km = 0`)
	if cars(nil) != 1 {
		t.Fatal("no car at all")
	}
	// A figure of their own, then the passenger's limit under it.
	h.mustExec(`UPDATE trip_occurrences SET own_price_eur = 1.50`)
	if cars(map[string]any{"budget_eur": 1.5}) != 1 {
		t.Fatal("a car within the budget is hidden")
	}
	if cars(map[string]any{"budget_eur": 1}) != 0 {
		t.Fatal("a car above the budget is offered")
	}
	if cars(map[string]any{"budget_eur": 0}) != 0 {
		t.Fatal("free only offered a paid car")
	}
	h.mustExec(`UPDATE trip_occurrences SET pricing_mode = 'free_contribution'`)
	if cars(map[string]any{"budget_eur": 0}) != 1 {
		t.Fatal("give-what-you-want is free enough")
	}
	rec := h.do(http.MethodPost, "/v1/options", optionsBody(map[string]any{"budget_eur": -1}), passenger)
	if rec.Code != http.StatusBadRequest || h.errorCode(rec) != "invalid_budget" {
		t.Fatalf("negative: %d %s", rec.Code, rec.Body.String())
	}
}
