// Command benchmark-places measures the embedded place and meeting-point data.
// It uses only the repository dataset and the public package API.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"sort"
	"time"

	"carpool/internal/places"
)

type queryCase struct {
	Query string `json:"query"`
	Want  string `json:"want"`
}

type queryResult struct {
	Query     string  `json:"query"`
	Want      string  `json:"want"`
	Found     bool    `json:"found"`
	Top       string  `json:"top,omitempty"`
	P50Micros float64 `json:"p50_us"`
	P95Micros float64 `json:"p95_us"`
	P99Micros float64 `json:"p99_us"`
}

type report struct {
	RunUTC                string        `json:"run_utc"`
	Settlements           int           `json:"settlements"`
	MeetingPoints         int           `json:"meeting_points"`
	SettlementsWithPoints int           `json:"settlements_with_points"`
	QueryCases            int           `json:"query_cases"`
	QuerySuccesses        int           `json:"query_successes"`
	Queries               []queryResult `json:"queries"`
}

func percentile(values []float64, p float64) float64 {
	sort.Float64s(values)
	if len(values) == 1 {
		return values[0]
	}
	pos := p * float64(len(values)-1)
	lo := int(pos)
	hi := lo + 1
	if hi >= len(values) {
		return values[lo]
	}
	return values[lo] + (values[hi]-values[lo])*(pos-float64(lo))
}

func main() {
	out := flag.String("out", "docs/routing-benchmarks/places-results.json", "JSON output path")
	repeats := flag.Int("repeats", 200, "search calls per query")
	flag.Parse()
	if *repeats < 1 {
		panic("repeats must be positive")
	}

	all := places.All()
	points := places.AllPoints()
	withPoints := 0
	for _, p := range all {
		if len(places.PointsFor(p.ID)) > 0 {
			withPoints++
		}
	}
	cases := []queryCase{
		{"Αλεξανδρούπολη", "Αλεξανδρούπολη"},
		{"Αλεξανδρουπολη", "Αλεξανδρούπολη"},
		{"alexandroupoli", "Αλεξανδρούπολη"},
		{"Alexandroypoli", "Αλεξανδρούπολη"},
		{"Κομοτηνή", "Κομοτηνή"},
		{"Kommotini", "Κομοτηνή"},
		{"Διδημότειχο", "Διδυμότειχο"},
		{"Didymoteixo", "Διδυμότειχο"},
		{"Xanthe", "Ξάνθη"},
		{"Ορεστιάδα, Έβρος", "Ορεστιάδα"},
		{"θεσσαλονικη", "Θεσσαλονίκη"},
		{"ηρακλειο", "Ηράκλειο"},
		{"πατρα", "Πάτρα"},
	}
	results := make([]queryResult, 0, len(cases))
	successes := 0
	for _, tc := range cases {
		// Warm the embedded index before timing. The first call loads the CSV
		// and should not be presented as normal request latency.
		places.Search(tc.Query, 8)
		var samples []float64
		var top string
		found := true
		for i := 0; i < *repeats; i++ {
			started := time.Now()
			got := places.Search(tc.Query, 8)
			samples = append(samples, float64(time.Since(started).Microseconds()))
			if len(got) == 0 {
				found = false
				continue
			}
			if top == "" {
				top = got[0].Name
			}
			if got[0].Name != tc.Want {
				found = false
			}
		}
		if found {
			successes++
		}
		results = append(results, queryResult{
			Query: tc.Query, Want: tc.Want, Found: found, Top: top,
			P50Micros: percentile(append([]float64(nil), samples...), .50),
			P95Micros: percentile(append([]float64(nil), samples...), .95),
			P99Micros: percentile(append([]float64(nil), samples...), .99),
		})
	}

	result := report{
		RunUTC: time.Now().UTC().Format(time.RFC3339), Settlements: len(all),
		MeetingPoints: len(points), SettlementsWithPoints: withPoints,
		QueryCases: len(cases), QuerySuccesses: successes, Queries: results,
	}
	data, err := json.MarshalIndent(result, "", "  ")
	if err != nil {
		panic(err)
	}
	if err := os.WriteFile(*out, append(data, '\n'), 0o644); err != nil {
		panic(err)
	}
	fmt.Printf("%s\n", data)
}
