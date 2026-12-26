package api_test

import (
	"context"
	"net/http"
	"testing"

	"carpool/internal/jobs"
)

func TestOptionsCountsEachLuggageSize(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	occurrence := h.anotherDriverOnTheRoad(t)
	h.mustExec(`UPDATE trip_occurrences
		SET luggage_suitcases = 1, luggage_cabins = 2, luggage_bulky = 0, luggage_capacity = 3
		WHERE id = $1`, occurrence)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")

	for _, tc := range []struct {
		size  string
		count int
		fits  bool
	}{
		{"suitcase", 1, true},
		{"suitcase", 2, false},
		// A cabin bag goes where a suitcase would.
		{"cabin", 3, true},
		{"cabin", 4, false},
		{"bulky", 1, false},
	} {
		out := h.options(t, passenger, optionsBody(map[string]any{"luggage": tc.size, "luggage_count": tc.count}))
		if len(out.Options) != 1 || out.Options[0].Fits != tc.fits {
			t.Errorf("%d × %s: options = %+v, want fits %v", tc.count, tc.size, out.Options, tc.fits)
		}
	}
}

func TestARouteKeepsItsLuggageBySize(t *testing.T) {
	h := newHarnessDeps(t, false, nil, withMaterializer)
	driver, _, tripID, _ := bookedTrip(t, h, "+306900001201", "+306900001202")
	var templateID string
	h.mustQuery(`SELECT template_id::text FROM trip_occurrences WHERE id = $1::uuid`, &templateID, tripID)
	h.mustExec(`INSERT INTO route_schedules (template_id, kind, weekdays, depart_earliest, depart_latest, effective_from)
		VALUES ($1::uuid, 'recurring', ARRAY[1,2,3,4,5,6,7], '15:00', '15:30', '2026-07-01')`, templateID)

	edit := func(items map[string]any) int {
		body := editBody("16:00", "16:30", 2)
		if items != nil {
			body["luggage_items"] = items
		}
		return h.do(http.MethodPut, "/v1/me/routes/"+templateID, body, driver).Code
	}
	read := func() (string, map[string]int) {
		var list struct {
			Routes []struct {
				Luggage string         `json:"luggage"`
				Items   map[string]int `json:"luggage_items"`
			} `json:"routes"`
		}
		h.decode(h.do(http.MethodGet, "/v1/me/routes", nil, driver), &list)
		return list.Routes[0].Luggage, list.Routes[0].Items
	}

	if code := edit(map[string]any{"suitcases": 1, "cabins": 2, "bulky": 0}); code != http.StatusOK {
		t.Fatalf("edit: %d", code)
	}
	size, items := read()
	// The summary old clients read: the largest size, and how many in all.
	if size != "suitcase" || items["suitcases"] != 1 || items["cabins"] != 2 {
		t.Errorf("route luggage = %s %v", size, items)
	}
	if err := jobs.NewMaterializer(h.pool, h.clock, testLocation()).Run(context.Background()); err != nil {
		t.Fatalf("materialising: %v", err)
	}
	var split int
	h.mustQuery(`SELECT count(*) FROM trip_occurrences
		WHERE template_id = $1::uuid AND id <> $2::uuid AND luggage_cabins = 2 AND luggage_capacity = 3`,
		&split, templateID, tripID)
	if split == 0 {
		t.Error("the departures did not take the split")
	}

	// Nothing that will carry anything: a boot that is full.
	if code := edit(map[string]any{"suitcases": 0, "cabins": 0, "bulky": 0}); code != http.StatusOK {
		t.Fatalf("empty boot: %d", code)
	}
	if size, _ := read(); size != "none" {
		t.Errorf("an empty boot reads %q", size)
	}

	for name, items := range map[string]map[string]any{
		"nine":     {"suitcases": 5, "cabins": 4, "bulky": 0},
		"negative": {"suitcases": -1, "cabins": 2, "bulky": 0},
	} {
		if code := edit(items); code != http.StatusBadRequest {
			t.Errorf("%s: %d, want 400", name, code)
		}
	}

	// A client that does not know the split sends none, and the split goes.
	if code := edit(nil); code != http.StatusOK {
		t.Fatalf("old client edit: %d", code)
	}
	if _, items := read(); items != nil {
		t.Errorf("split survived an edit without it: %v", items)
	}
}
