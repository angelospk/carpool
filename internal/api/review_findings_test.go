package api_test

import (
	"context"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"carpool/internal/store/testdb"
)

// An own-car estimate is built on that car's fuel alone: the other pump price
// neither dates it nor has to exist.
func TestAnOwnCarEstimateUsesOnlyItsFuel(t *testing.T) {
	road := [][2]float64{{25.8743, 40.8476}, {26.1717, 40.8975}}
	h, token := estimateRoutedAlong(t, road, 29)
	h.mustExec(`INSERT INTO driver_profiles (user_id, car_model, car_plate)
		SELECT id, 'Polo', 'XYZ-9876' FROM users WHERE phone = '+306903000011'`)
	testdb.GiveEveryDriverACar(t, h.pool)
	h.mustExec(`UPDATE vehicles SET fuel = 'petrol'`)
	h.mustExec(`UPDATE fuel_prices SET updated_at = '2026-07-01' WHERE fuel = 'diesel'`)
	h.mustExec(`UPDATE fuel_prices SET updated_at = '2026-07-20' WHERE fuel = 'petrol'`)

	body := map[string]any{
		"origin_lon": 25.8743, "origin_lat": 40.8476,
		"destination_lon": 26.1717, "destination_lat": 40.8975, "my_car": true,
	}
	asOf := func() string {
		t.Helper()
		rec := h.do(http.MethodPost, "/v1/estimates", body, token)
		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d; body %s", rec.Code, rec.Body.String())
		}
		var got struct {
			Assumptions struct {
				AsOf string `json:"fuel_price_as_of"`
			} `json:"assumptions"`
		}
		h.decode(rec, &got)
		return got.Assumptions.AsOf
	}
	if got := asOf(); got != "2026-07-20" {
		t.Errorf("as of %s, want the petrol price's 2026-07-20", got)
	}
	h.mustExec(`DELETE FROM fuel_prices WHERE fuel = 'diesel'`)
	asOf()
}

// The same journey posted again with another car picked keeps one request, and
// the request remembers the car picked last.
func TestARepeatedRequestKeepsTheNewlyPickedCar(t *testing.T) {
	h := newRoutedMatcherHarness(t)
	_, _, booked := h.bookedTrip(t)
	h.anotherDriverOnTheRoad(t)
	passenger, _ := h.signUp("+306900000050", "Επιβάτης")
	h.mustExec(`UPDATE trip_occurrences SET seats_free = seats_total WHERE id = $1`, booked)
	cars := h.options(t, passenger, optionsBody(nil)).Options
	if len(cars) < 2 {
		t.Fatalf("the fixture offers %d cars on this road", len(cars))
	}
	for _, pick := range []string{cars[0].OccurrenceID, cars[1].OccurrenceID} {
		rec := h.do(http.MethodPost, "/v1/requests", optionsBody(map[string]any{"prefer_occurrence_id": pick}), passenger)
		if rec.Code/100 != 2 {
			t.Fatalf("request: %d %s", rec.Code, rec.Body.String())
		}
		var got string
		h.mustQuery(`SELECT string_agg(preferred_occurrence_id::text, ',') FROM ride_requests
			WHERE preferred_occurrence_id IS NOT NULL`, &got)
		if got != pick {
			t.Fatalf("preferred = %s, want %s", got, pick)
		}
	}
}

// A booking being written while somebody changes gender is seen by the check,
// whether it is their own seat or another rider's in a car they are already in.
func TestAGenderChangeWaitsForABookingBeingWritten(t *testing.T) {
	for _, tc := range []struct {
		name, restricted, changer string
		lock                      string
	}{
		// Accept holds the passenger's row FOR SHARE and books them.
		{"own seat", "+306900000041", "+306900000050",
			`SELECT 1 FROM users WHERE phone = '+306900000050' FOR SHARE`},
		// Accept holds the occurrence and books somebody else into it.
		{"another rider", "+306900000051", "+306900000050",
			`SELECT 1 FROM trip_occurrences FOR UPDATE`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			h := newRoutedMatcherHarness(t)
			occurrence := h.anotherDriverOnTheRoad(t)
			changer, _ := h.signUp(tc.changer, "Νίκη")
			h.signUp("+306900000051", "Μαρία")
			h.mustExec(`UPDATE users SET gender = 'female'`)
			h.mustExec(`UPDATE users SET women_only = true WHERE phone = $1`, tc.restricted)
			book := func(exec func(string, ...any), phone string) {
				exec(`WITH rr AS (
						INSERT INTO ride_requests (passenger_id, origin, destination, window_start, window_end, kind, status)
						SELECT id, ST_SetSRID(ST_MakePoint(25.85,40.85),4326), ST_SetSRID(ST_MakePoint(25.95,40.85),4326),
						       '2026-07-30T04:30:00Z', '2026-07-30T06:00:00Z', 'open', 'matched'
						  FROM users WHERE phone = $2
						RETURNING id, passenger_id
					), ask AS (
						INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km, pickup_point, dropoff_point,
							suggested_price_eur, itinerary_version, status, expires_at)
						SELECT id, $1, 0, 0, ST_SetSRID(ST_MakePoint(25.85,40.85),4326),
							ST_SetSRID(ST_MakePoint(25.95,40.85),4326), 1, 0, 'accepted', now() + interval '1 hour' FROM rr
						RETURNING id, request_id
					)
					INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur, pickup_point, dropoff_point)
					SELECT $1, rr.id, rr.passenger_id, ask.id, 1, 1,
						ST_SetSRID(ST_MakePoint(25.85,40.85),4326), ST_SetSRID(ST_MakePoint(25.95,40.85),4326)
					  FROM rr, ask`, occurrence, phone)
			}
			// The rider case: the changer already sits in the car.
			booked := tc.changer
			if tc.name == "another rider" {
				book(h.mustExec, tc.changer)
				booked = tc.restricted
			}

			ctx := context.Background()
			tx, err := h.pool.BeginTx(ctx, pgx.TxOptions{})
			if err != nil {
				t.Fatal(err)
			}
			defer func() { _ = tx.Rollback(ctx) }()
			txExec := func(sql string, args ...any) {
				if _, err := tx.Exec(ctx, sql, args...); err != nil {
					t.Error(err)
				}
			}
			txExec(tc.lock)
			book(txExec, booked)

			done := make(chan int, 1)
			go func() {
				done <- h.do(http.MethodPatch, "/v1/me", map[string]any{"gender": "male"}, changer).Code
			}()
			select {
			case code := <-done:
				t.Fatalf("answered %d while the booking was still being written", code)
			case <-time.After(500 * time.Millisecond):
			}
			if err := tx.Commit(ctx); err != nil {
				t.Fatal(err)
			}
			if code := <-done; code != http.StatusConflict {
				t.Fatalf("code = %d, want 409", code)
			}
		})
	}
}

// A reported request keeps its number, so the form does not promise otherwise.
func TestTheGuestFormSaysAReportKeepsTheNumber(t *testing.T) {
	w := newGuestWorld(t)
	_, rec := w.browser("198.51.100.1").ask(form())
	page := w.browser("198.51.100.2").send(http.MethodPost, "/s/ktel/ask", form()).Body.String()
	if !strings.Contains(page, "εκτός αν γίνει αναφορά") {
		t.Fatalf("no reporting exception (%d): %s", rec.Code, page)
	}
}
