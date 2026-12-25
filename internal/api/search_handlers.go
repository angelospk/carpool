package api

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/asks"
	"carpool/internal/domain"
	"carpool/internal/geo"
	"carpool/internal/store"
)

// journeyBody is what a search and a request say about a journey.
type journeyBody struct {
	OriginLon      float64   `json:"origin_lon"`
	OriginLat      float64   `json:"origin_lat"`
	DestinationLon float64   `json:"destination_lon"`
	DestinationLat float64   `json:"destination_lat"`
	WindowStart    time.Time `json:"window_start"`
	WindowEnd      time.Time `json:"window_end"`
	Seats          *int      `json:"seats"`
	// Luggage is what they are bringing. Absent means a bag they can hold,
	// which is most people; the one bringing skis is the one who will happily
	// say so.
	Luggage string `json:"luggage"`
	// LuggageCount is how many of them. Absent means one when a size was given
	// and none when it was not, so a client that has not been updated keeps
	// meaning what it used to.
	LuggageCount  *int       `json:"luggage_count"`
	Pet           bool       `json:"pet"`
	LatestArrival *time.Time `json:"latest_arrival"`
}

type journey struct {
	seats   int
	luggage domain.Luggage
	count   int
}

// checkJourney validates a journey, writing the error itself when it is not
// one.
func (d Deps) checkJourney(w http.ResponseWriter, r *http.Request, body journeyBody) (journey, bool) {
	seats, problem := seatsProblem(body.Seats, 1, maxPartySeats)
	if problem != nil {
		writeError(w, http.StatusBadRequest, problem.code, problem.message)
		return journey{}, false
	}
	luggage := domain.LuggageNone
	if body.Luggage != "" {
		parsed, err := domain.ParseLuggage(body.Luggage)
		if err != nil {
			writeError(w, http.StatusBadRequest, "invalid_luggage",
				"that is not a luggage size this app knows")
			return journey{}, false
		}
		luggage = parsed
	}
	// The pair has to agree: "none" is nothing, and nothing is "none". The
	// schema refuses the other combinations, and a 500 from a CHECK is a worse
	// way to learn it than a 400 that says so.
	count := 1
	if luggage == domain.LuggageNone {
		count = 0
	}
	if body.LuggageCount != nil {
		count = *body.LuggageCount
	}
	if (luggage == domain.LuggageNone) != (count == 0) || count < 0 || count > maxLuggageItems {
		writeError(w, http.StatusBadRequest, "invalid_luggage",
			"say how many items you are bringing, between one and four, or say you have none")
		return journey{}, false
	}
	if !body.WindowStart.Before(body.WindowEnd) {
		writeError(w, http.StatusBadRequest, "invalid_request", "window_start must precede window_end")
		return journey{}, false
	}
	if problem := d.windowProblem(body.WindowStart, body.WindowEnd); problem != nil {
		writeError(w, http.StatusBadRequest, problem.code, problem.message)
		return journey{}, false
	}
	if body.LatestArrival != nil && !body.LatestArrival.After(body.WindowStart) {
		writeError(w, http.StatusBadRequest, "invalid_request", "latest_arrival must be after window_start")
		return journey{}, false
	}
	if problem := distanceProblem(body.OriginLon, body.OriginLat, body.DestinationLon, body.DestinationLat); problem != nil {
		writeError(w, http.StatusBadRequest, problem.code, problem.message)
		return journey{}, false
	}
	// Both ends have to be in the country. Nothing narrower: there is no map,
	// no toll data and no routing outside Greece.
	for _, end := range []struct {
		what     string
		lon, lat float64
	}{
		{"pickup", body.OriginLon, body.OriginLat},
		{"destination", body.DestinationLon, body.DestinationLat},
	} {
		_, err := store.RegionAt(r.Context(), d.Pool, end.lon, end.lat)
		if errors.Is(err, store.ErrOutsideGreece) {
			writeError(w, http.StatusBadRequest, "outside_country",
				"the "+end.what+" is outside Greece, which is as far as this app goes")
			return journey{}, false
		}
		if err != nil {
			writeError(w, http.StatusInternalServerError, "internal", "could not locate the trip")
			return journey{}, false
		}
	}
	return journey{seats: seats, luggage: luggage, count: count}, true
}

// handleOptions shows the cars that could take a journey, asking nobody.
func (d Deps) handleOptions(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	// The names are accepted so that one body serves the search and the request
	// made from it, and ignored: nothing here is shown to anybody.
	var body struct {
		journeyBody
		OriginLabel      string `json:"origin_label"`
		DestinationLabel string `json:"destination_label"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	j, ok := d.checkJourney(w, r, body.journeyBody)
	if !ok {
		return
	}
	found, err := d.Asks.Preview(r.Context(), asks.Search{
		PassengerID: userID,
		Origin:      geo.Point{Lon: body.OriginLon, Lat: body.OriginLat},
		Destination: geo.Point{Lon: body.DestinationLon, Lat: body.DestinationLat},
		WindowStart: body.WindowStart, WindowEnd: body.WindowEnd,
		Seats: j.seats, Luggage: j.luggage, LuggageCount: j.count,
		Pet: body.Pet, LatestArrival: body.LatestArrival,
	})
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not look for cars")
		return
	}
	out := make([]map[string]any, 0, len(found))
	for _, o := range found {
		var price *float64
		if o.MaxPriceEUR > 0 {
			price = &o.MaxPriceEUR
		}
		out = append(out, map[string]any{
			"occurrence_id":  o.OccurrenceID,
			"depart_at":      d.inZone(o.DepartAt),
			"arrive_at":      d.inZone(o.ArriveAt),
			"max_price_eur":  price,
			"fits":           o.Fits,
			"rating_average": o.RatingAverage,
			"rating_count":   o.RatingCount,
		})
	}
	w.Header().Set("Cache-Control", "private, no-store")
	writeJSON(w, http.StatusOK, map[string]any{"options": out})
}

const (
	maxPetName = 40
	maxPetNote = 200
)

func (d Deps) handleGetPet(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	pet, err := store.ReadPet(r.Context(), d.Pool, userID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		writeError(w, http.StatusInternalServerError, "internal", "could not load your pet")
		return
	}
	var out any
	if err == nil {
		out = map[string]any{"species": pet.Species, "size": pet.Size, "name": pet.Name,
			"caged": pet.Caged, "note": pet.Note}
	}
	w.Header().Set("Cache-Control", "private, no-store")
	writeJSON(w, http.StatusOK, map[string]any{"pet": out})
}

func (d Deps) handlePutPet(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	var body struct {
		Species string `json:"species"`
		Size    string `json:"size"`
		Name    string `json:"name"`
		Caged   bool   `json:"caged"`
		Note    string `json:"note"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	pet := store.Pet{Species: body.Species, Size: body.Size, Caged: body.Caged,
		Name: strings.TrimSpace(body.Name), Note: strings.TrimSpace(body.Note)}
	switch {
	case pet.Species != "dog" && pet.Species != "cat" && pet.Species != "other",
		pet.Size != "small" && pet.Size != "medium" && pet.Size != "large",
		len([]rune(pet.Name)) > maxPetName, len([]rune(pet.Note)) > maxPetNote:
		writeError(w, http.StatusBadRequest, "invalid_pet", "that is not a pet card this app can keep")
		return
	}
	// A driver reads these before agreeing to anything, so they are no place
	// for a phone number.
	for _, text := range []string{pet.Name, pet.Note} {
		if found, kind := domain.HasContactDetails(text); found {
			writeError(w, http.StatusBadRequest, "pet_contains_"+string(kind),
				"take the contact details out; drivers read this before you agree on anything")
			return
		}
	}
	if err := store.SavePet(r.Context(), d.Pool, userID, pet); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not save your pet")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleDeletePet(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	if err := store.DeletePet(r.Context(), d.Pool, userID); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not delete your pet")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// askedJSON is the drivers a request has been put to, without names: what the
// waiting screen draws.
func (d Deps) askedJSON(r *http.Request, requestID uuid.UUID) ([]map[string]any, error) {
	asked, err := store.AskedDrivers(r.Context(), d.Pool, requestID, d.now())
	if err != nil {
		return nil, err
	}
	out := make([]map[string]any, 0, len(asked))
	for _, a := range asked {
		out = append(out, map[string]any{"status": a.Status, "depart_at": d.inZone(a.DepartAt)})
	}
	return out, nil
}
