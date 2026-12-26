package api

import "net/http"

// Support is what «Στήριξε το έργο» says. Every figure comes from the
// deployment; with none set the screen writes no numbers.
type Support struct {
	Costs     []Cost
	DonateURL string
	CodeURL   string
}

// Cost is one running cost per month, in cents.
type Cost struct {
	Label string
	Cents int
}

func (d Deps) handleSupport(w http.ResponseWriter, _ *http.Request) {
	items := make([]map[string]any, 0, len(d.Support.Costs))
	total := 0
	for _, c := range d.Support.Costs {
		total += c.Cents
		items = append(items, map[string]any{"label": c.Label, "eur": float64(c.Cents) / 100})
	}
	out := map[string]any{"items": items, "total_eur": nil, "donate_url": d.Support.DonateURL, "code_url": d.Support.CodeURL}
	if len(items) > 0 {
		out["total_eur"] = float64(total) / 100
	}
	writeJSON(w, http.StatusOK, out)
}
