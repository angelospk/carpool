package api

import (
	"log/slog"
	"net/http"
	"strconv"

	"carpool/internal/store"
)

// handlePopularPlaces answers the home signs for where the phone is.
func (d Deps) handlePopularPlaces(w http.ResponseWriter, r *http.Request) {
	lat, errLat := strconv.ParseFloat(r.URL.Query().Get("lat"), 64)
	lon, errLon := strconv.ParseFloat(r.URL.Query().Get("lon"), 64)
	// Written as "inside the range" so that NaN fails too.
	if errLat != nil || errLon != nil || !(lat >= -90 && lat <= 90) || !(lon >= -180 && lon <= 180) {
		writeError(w, http.StatusBadRequest, "bad_position", "lat and lon are required")
		return
	}
	places, err := store.PopularPlaces(r.Context(), d.Pool, lat, lon, d.now())
	if err != nil {
		slog.Error("reading popular places", "error", err)
		writeError(w, http.StatusInternalServerError, "internal", "could not load places")
		return
	}
	out := make([]map[string]any, 0, len(places))
	for _, p := range places {
		out = append(out, map[string]any{
			"label": p.Label, "lat": p.Lat, "lon": p.Lon, "km": p.Km,
			"rides_last_month": p.Rides,
		})
	}
	w.Header().Set("Cache-Control", "private, no-store")
	writeJSON(w, http.StatusOK, map[string]any{"places": out})
}
