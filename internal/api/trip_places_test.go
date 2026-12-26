package api_test

import (
	"context"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"carpool/internal/account"
	"carpool/internal/api"
	"carpool/internal/plates"
)

type countingLookup struct {
	next plates.Lookup
	n    int
}

func (c *countingLookup) Lookup(ctx context.Context, plate string) (plates.Car, error) {
	c.n++
	return c.next.Lookup(ctx, plate)
}

func TestPlateLookup(t *testing.T) {
	mock, err := plates.NewMock(true)
	if err != nil {
		t.Fatal(err)
	}
	lookup := &countingLookup{next: mock}
	h := newHarnessDeps(t, false, nil, func(d *api.Deps) { d.Plates = lookup })
	token, _ := h.signUp("+306900000031", "Οδηγός")

	h.status(t, http.StatusUnauthorized, "", http.MethodGet, "/v1/vehicles/plate/EBK4821", nil, "")
	h.status(t, http.StatusBadRequest, "invalid_request", http.MethodGet, "/v1/vehicles/plate/12", nil, token)
	rec := h.do(http.MethodGet, "/v1/vehicles/plate/ebk-4821", nil, token)
	var car map[string]any
	h.decode(rec, &car)
	for _, k := range []string{"make", "model", "engine_cc", "colour", "first_year", "insured", "kteo_until"} {
		if _, ok := car[k]; !ok {
			t.Errorf("no %q in %v", k, car)
		}
	}
	if len(car) != 7 {
		t.Errorf("more than the contract: %v", car)
	}
	// The same car written in Greek capitals is one cache row.
	h.status(t, http.StatusOK, "", http.MethodGet, "/v1/vehicles/plate/"+url.PathEscape("ΕΒΚ 4821"), nil, token)
	if lookup.n != 1 {
		t.Errorf("registry asked %d times", lookup.n)
	}
	h.status(t, http.StatusNotFound, "plate_not_found", http.MethodGet, "/v1/vehicles/plate/EBK0000", nil, token)
}

func TestPlateLookupWithNoRegistryIsUnavailable(t *testing.T) {
	h := newHarness(t)
	token, _ := h.signUp("+306900000031", "Οδηγός")
	h.status(t, http.StatusServiceUnavailable, "lookup_unavailable", http.MethodGet, "/v1/vehicles/plate/EBK4821", nil, token)
}

func TestMeetingPointPhoto(t *testing.T) {
	h := newHarness(t)
	_, passenger, _ := h.bookedTrip(t)
	stranger, _ := h.signUp("+306900000099", "Ξένος")
	p := h.nearAPoint()
	path := "/v1/places/points/photo?point=" + url.QueryEscape(p.ID)
	list := func() string {
		return h.do(http.MethodGet, "/v1/places/points?place="+url.QueryEscape(p.PlaceID), nil, passenger).Body.String()
	}
	if !strings.Contains(list(), `"photo_url":null`) {
		t.Fatalf("list = %s", list())
	}

	if rec := h.upload(http.MethodPut, path, aJPEG(t, 40, 30), stranger); rec.Code != http.StatusForbidden {
		t.Fatalf("stranger: %d %s", rec.Code, rec.Body.String())
	}
	if rec := h.upload(http.MethodPut, "/v1/places/points/photo?point=node/1", aJPEG(t, 40, 30), passenger); rec.Code != http.StatusNotFound {
		t.Fatalf("no such point: %d", rec.Code)
	}
	if rec := h.upload(http.MethodPut, path, []byte("text"), passenger); rec.Code != http.StatusBadRequest {
		t.Fatalf("not an image: %d", rec.Code)
	}
	codes := make(chan int, 4)
	together(4, func() { codes <- h.upload(http.MethodPut, path, aJPEG(t, 40, 30), passenger).Code })
	for range 4 {
		if c := <-codes; c != http.StatusNoContent {
			t.Fatalf("upload: %d", c)
		}
	}
	var first string
	h.mustQuery(`SELECT encode(sha256,'hex') FROM meeting_point_photos`, &first)
	h.upload(http.MethodPut, path, aJPEG(t, 90, 90), passenger)
	var after string
	h.mustQuery(`SELECT encode(sha256,'hex') FROM meeting_point_photos`, &after)
	if first != after {
		t.Error("the second photo replaced the first")
	}
	if !strings.Contains(list(), `"photo_url":"/v1/places/points/photo?point=`) {
		t.Fatalf("list = %s", list())
	}
	rec := h.do(http.MethodGet, path, nil, stranger)
	if rec.Code != http.StatusOK || rec.Header().Get("Content-Type") != "image/jpeg" {
		t.Fatalf("get: %d", rec.Code)
	}

	remove := "/v1/moderation/places/points/photo?point=" + url.QueryEscape(p.ID)
	if rec := h.do(http.MethodDelete, remove, nil, passenger); rec.Code == http.StatusNoContent {
		t.Fatal("anybody can remove a photo")
	}
	h.makeModerator("+306900000099")
	h.status(t, http.StatusNoContent, "", http.MethodDelete, remove, nil, stranger)
	h.status(t, http.StatusNotFound, "not_found", http.MethodGet, path, nil, passenger)
}

func TestErasureTakesWhatTheTripDayKept(t *testing.T) {
	h := newHarness(t)
	_, passenger, occ := h.bookedTrip(t)
	h.leavesIn(10 * time.Minute)
	booking := h.bookingOf(t, "+306900000032")
	h.status(t, http.StatusNoContent, "", http.MethodPost, "/v1/bookings/"+booking+"/plate-confirm",
		map[string]any{"matches": true}, passenger)
	h.status(t, http.StatusOK, "", http.MethodPost, "/v1/bookings/"+booking+"/stop-request", nil, passenger)
	h.mustExec(`UPDATE vehicles SET plate = 'ebk-4821'`)
	h.mustExec(`INSERT INTO plate_lookups (plate, car, fetched_at) VALUES ('ΕΒΚ4821', '{}', now())`)

	var driverID uuid.UUID
	h.mustQuery(`SELECT driver_id FROM route_templates t JOIN trip_occurrences o ON o.template_id = t.id WHERE o.id = $1`,
		&driverID, occ)
	if err := account.NewService(h.pool, h.clock).Delete(context.Background(), driverID); err != nil {
		t.Fatal(err)
	}
	for _, table := range []string{"plate_confirmations", "plate_lookups"} {
		if n := h.count1(t, `SELECT count(*) FROM `+table); n != 0 {
			t.Errorf("%s keeps %d rows", table, n)
		}
	}
}
