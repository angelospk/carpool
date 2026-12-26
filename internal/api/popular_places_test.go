package api_test

import (
	"net/http"
	"testing"
	"time"
)

type popularPlace struct {
	Label string  `json:"label"`
	Lat   float64 `json:"lat"`
	Lon   float64 `json:"lon"`
	Km    int     `json:"km"`
	Rides *int    `json:"rides_last_month"`
}

func (h *harness) popular(token, query string) []popularPlace {
	h.t.Helper()
	rec := h.do(http.MethodGet, "/v1/places/popular?"+query, nil, token)
	if rec.Code != http.StatusOK {
		h.t.Fatalf("GET popular = %d: %s", rec.Code, rec.Body.String())
	}
	var body struct {
		Places []popularPlace `json:"places"`
	}
	h.decode(rec, &body)
	return body.Places
}

// The home signs: a destination is named from real routes; the month's count
// only from completed rides and only with at least three different people.
func TestPopularPlacesCountNeedsThreePeople(t *testing.T) {
	h := newHarness(t)
	_, passenger, occ := h.bookedTrip(t)
	near := "lat=40.85&lon=25.80"

	// One driver's destination is that driver's business: no sign.
	if got := h.popular(passenger, near); len(got) != 0 {
		t.Fatalf("a single driver made a public sign: %+v", got)
	}
	h.otherDriversTo(occ, 2)

	got := h.popular(passenger, near)
	if len(got) != 1 || got[0].Label != "B" || got[0].Km != 17 {
		t.Fatalf("places = %+v, want one sign for B at 17 km", got)
	}
	if got[0].Rides != nil {
		t.Fatalf("an upcoming ride counted: %d", *got[0].Rides)
	}

	h.mustExec(`UPDATE bookings SET status = 'completed' WHERE occurrence_id = $1`, occ)
	h.mustExec(`UPDATE trip_occurrences SET depart_earliest = $2,
	            depart_latest = $2 WHERE id = $1`, occ, h.clock.Now().Add(-48*time.Hour))
	if got = h.popular(passenger, near); got[0].Rides != nil {
		t.Fatalf("two people is under the floor, got %d", *got[0].Rides)
	}

	h.addSecondPassenger(t, occ)
	h.mustExec(`UPDATE bookings SET status = 'completed' WHERE occurrence_id = $1`, occ)
	got = h.popular(passenger, near)
	if got[0].Rides == nil || *got[0].Rides != 1 {
		t.Fatalf("rides = %v, want 1 with three people", got[0].Rides)
	}

	if far := h.popular(passenger, "lat=37.98&lon=23.72"); len(far) != 0 {
		t.Fatalf("places far from every route = %+v", far)
	}
}

func TestPopularPlacesHideGroupRoutesAndNeedAPosition(t *testing.T) {
	h := newHarness(t)
	driver, passenger, _ := h.bookedTrip(t)
	group := h.createGroup(driver, "Νοσοκομείο")
	h.mustExec(`UPDATE route_templates SET group_id = $1::uuid`, group.ID)
	if got := h.popular(passenger, "lat=40.85&lon=25.80"); len(got) != 0 {
		t.Fatalf("a group route made a public sign: %+v", got)
	}
	rec := h.do(http.MethodGet, "/v1/places/popular?lat=999&lon=1", nil, passenger)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("bad position = %d", rec.Code)
	}
}

// otherDriversTo copies the route of an occurrence to n more drivers.
func (h *harness) otherDriversTo(occurrence any, n int) {
	h.t.Helper()
	for i := range n {
		h.mustExec(`
WITH u AS (
	INSERT INTO users SELECT (jsonb_populate_record(u, jsonb_build_object(
	       'id', gen_random_uuid(), 'phone', '+30690000010' || ($2::int)::text))).*
	  FROM users u
	  JOIN route_templates t ON t.driver_id = u.id
	  JOIN trip_occurrences o ON o.template_id = t.id
	 WHERE o.id = $1
	RETURNING id),
p AS (
	INSERT INTO driver_profiles SELECT (jsonb_populate_record(d, jsonb_build_object('user_id', u.id))).*
	  FROM u, driver_profiles d
	  JOIN route_templates t ON t.driver_id = d.user_id
	  JOIN trip_occurrences o ON o.template_id = t.id
	 WHERE o.id = $1
	RETURNING user_id),
v AS (
	INSERT INTO vehicles SELECT (jsonb_populate_record(v, jsonb_build_object(
	       'id', gen_random_uuid(), 'owner_id', p.user_id, 'plate', 'TST' || ($2::int)::text))).*
	  FROM p, vehicles v
	  JOIN route_templates t ON t.vehicle_id = v.id
	  JOIN trip_occurrences o ON o.template_id = t.id
	 WHERE o.id = $1
	RETURNING id, owner_id)
INSERT INTO route_templates SELECT (jsonb_populate_record(t, jsonb_build_object(
       'id', gen_random_uuid(), 'driver_id', v.owner_id, 'vehicle_id', v.id))).*
  FROM v, route_templates t JOIN trip_occurrences o ON o.template_id = t.id
 WHERE o.id = $1`, occurrence, i)
	}
}
