package places

import (
	_ "embed"
	"encoding/csv"
	"strconv"
	"strings"
	"sync"
)

// Where in a town, once two people have agreed on the town.
//
// A settlement node in OSM is a label position; it can sit in a field. Two
// people who have agreed on Φέρες still have to agree on where in Φέρες, and
// without a list they do it over the phone, badly.
//
// The list is landmarks OSM already carries — the ΚΤΕΛ, the station, the port,
// the petrol station — ranked by how findable they are rather than how central.
// Everyone in a Greek village can point at the petrol station.
//
// A settlement with nothing tagged gets nothing. An earlier plan filled the gap
// with a synthetic "Κέντρο <village>" at the settlement node, which is a
// coordinate wearing a confident name, and being findable is the only promise a
// meeting point makes. Roughly one settlement in five has points; every city
// does, and nine towns in ten.
//
// © OpenStreetMap contributors, ODbL.

//go:embed data/meeting-points.csv
var pointsData string

// MeetingPoint is somewhere a driver can be told to wait.
type MeetingPoint struct {
	ID string `json:"id"`
	// PlaceID is the settlement this belongs to, as Place.ID.
	PlaceID string `json:"place_id"`
	// Kind is bus_station, train_station, port, fuel or parking. The app shows
	// it, because "the petrol station" and "the port" are found differently.
	Kind   string  `json:"kind"`
	Name   string  `json:"name"`
	NameEn string  `json:"name_en,omitempty"`
	Lon    float64 `json:"lon"`
	Lat    float64 `json:"lat"`
	// PhotoURL is filled by the API when somebody has photographed the point.
	PhotoURL *string `json:"photo_url"`
}

var (
	pointsOnce sync.Once
	byPlace    map[string][]MeetingPoint
	allPoints  []MeetingPoint
)

func loadPoints() {
	r := csv.NewReader(strings.NewReader(pointsData))
	rows, err := r.ReadAll()
	if err != nil || len(rows) < 2 {
		// Embedded at build time, so this can only mean a broken binary.
		panic("places: meeting points unreadable")
	}

	col := map[string]int{}
	for i, h := range rows[0] {
		col[h] = i
	}

	byPlace = make(map[string][]MeetingPoint, len(rows))
	for _, row := range rows[1:] {
		lon, errLon := strconv.ParseFloat(row[col["lon"]], 64)
		lat, errLat := strconv.ParseFloat(row[col["lat"]], 64)
		if errLon != nil || errLat != nil {
			// Skipping quietly would let a broken harvest lose meeting points
			// one at a time with nothing to show for it. The file is embedded
			// at build time, so this can only be a broken build.
			panic("places: meeting point with an unreadable coordinate: " + row[col["osm_id"]])
		}
		p := MeetingPoint{
			// The type as well as the number. Only nodes are harvested today,
			// for the same reason harvest-places.py takes only nodes -- the
			// centre of a way's bounding box is not guaranteed to be anywhere a
			// car can stop -- but an id without its type is not an identity,
			// and the two spaces overlap.
			ID:      row[col["osm_type"]] + "/" + row[col["osm_id"]],
			PlaceID: row[col["place_id"]],
			Kind:    row[col["kind"]],
			Name:    row[col["name"]],
			NameEn:  row[col["name_en"]],
			Lon:     lon,
			Lat:     lat,
		}
		byPlace[p.PlaceID] = append(byPlace[p.PlaceID], p)
		allPoints = append(allPoints, p)
	}
}

// PointsFor returns the meeting points of one settlement, best first, or nil if
// it has none. Nil is a real answer here: see the note above about not
// inventing one.
func PointsFor(placeID string) []MeetingPoint {
	pointsOnce.Do(loadPoints)
	return byPlace[placeID]
}

// AllPoints returns every meeting point, for tests and diagnostics.
func AllPoints() []MeetingPoint {
	pointsOnce.Do(loadPoints)
	return allPoints
}

// ByID returns one settlement. It exists because anything validating a proposal
// has to know what the place actually is: how far from its centre a coordinate
// may plausibly be depends on whether it is a city or five houses.
func ByID(id string) (Place, bool) {
	once.Do(load)
	byIDOnce.Do(func() {
		byID = make(map[string]Place, len(index))
		for _, e := range index {
			byID[e.Place.ID] = e.Place
		}
	})
	p, ok := byID[id]
	return p, ok
}

var (
	byIDOnce sync.Once
	byID     map[string]Place
)
