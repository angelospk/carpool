// Command osrmstub answers the two OSRM calls the API makes with straight
// lines, so the journeys (scripts/journeys.sh) need no map data.
package main

import (
	"encoding/json"
	"flag"
	"log"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"
)

func main() {
	addr := flag.String("addr", "127.0.0.1:5099", "where to listen")
	flag.Parse()
	srv := &http.Server{Addr: *addr, Handler: http.HandlerFunc(serve), ReadHeaderTimeout: 5 * time.Second}
	log.Fatal(srv.ListenAndServe())
}

func serve(w http.ResponseWriter, r *http.Request) {
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	if len(parts) != 4 {
		http.NotFound(w, r)
		return
	}
	var points [][2]float64
	for _, pair := range strings.Split(parts[3], ";") {
		lonText, latText, _ := strings.Cut(pair, ",")
		lon, errLon := strconv.ParseFloat(lonText, 64)
		lat, errLat := strconv.ParseFloat(latText, 64)
		if errLon != nil || errLat != nil {
			http.Error(w, "bad coordinate", http.StatusBadRequest)
			return
		}
		points = append(points, [2]float64{lon, lat})
	}
	answer := map[string]any{"code": "Ok"}
	if parts[0] == "nearest" {
		answer["waypoints"] = []map[string]any{{"location": points[0], "distance": 0}}
	} else {
		var metres float64
		line := [][2]float64{points[0]}
		for i := 1; i < len(points); i++ {
			a, b := points[i-1], points[i]
			metres += distance(a, b)
			for step := 1; step <= 20; step++ {
				f := float64(step) / 20
				line = append(line, [2]float64{a[0] + f*(b[0]-a[0]), a[1] + f*(b[1]-a[1])})
			}
		}
		var geometry any = map[string]any{"type": "LineString", "coordinates": line}
		if r.URL.Query().Get("geometries") == "polyline6" {
			geometry = encode(line)
		}
		answer["routes"] = []map[string]any{{
			"distance": metres, "duration": metres / 16.7, "geometry": geometry, "legs": []any{},
		}}
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(answer)
}

func distance(a, b [2]float64) float64 {
	const perDegree = 111_195.0
	x := (b[0] - a[0]) * math.Cos((a[1]+b[1])/2*math.Pi/180)
	return perDegree * math.Hypot(x, b[1]-a[1])
}

// encode writes the line as a precision 6 polyline, latitude first.
func encode(line [][2]float64) string {
	var out strings.Builder
	var prevLat, prevLon int64
	put := func(v int64) {
		u := v << 1
		if v < 0 {
			u = ^u
		}
		for u >= 0x20 {
			out.WriteByte(byte((0x20 | (u & 0x1f)) + 63))
			u >>= 5
		}
		out.WriteByte(byte(u + 63))
	}
	for _, p := range line {
		lat, lon := int64(math.Round(p[1]*1e6)), int64(math.Round(p[0]*1e6))
		put(lat - prevLat)
		put(lon - prevLon)
		prevLat, prevLon = lat, lon
	}
	return out.String()
}
