package bookings_test

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/notices"
)

// What a cancellation says, and which of the two people it is said to.
//
// Counting the queued rows is not enough, and for months that was all anybody
// counted: every one of these notices was queued in a shape the dispatcher
// could not read, so nobody was ever told their ride was off, and every test
// went on passing. What has to hold is that the right person is named and that
// what reaches them is true from where they are standing — a passenger has lost
// a ride, a driver has a seat back, and one sentence cannot be both.
func TestACancellationTellsTheOtherSideWhatHappenedToThem(t *testing.T) {
	t.Run("a passenger giving back a seat tells the driver", func(t *testing.T) {
		w := newWorld(t)
		if err := w.svc.Cancel(context.Background(), w.fromAsk, w.passengerID); err != nil {
			t.Fatalf("Cancel: %v", err)
		}
		assertNotice(t, w.pool, notices.BookingCancelledForDriver, w.driverID)
	})

	t.Run("a driver dropping a passenger tells the passenger", func(t *testing.T) {
		w := newWorld(t)
		if err := w.svc.Cancel(context.Background(), w.fromAsk, w.driverID); err != nil {
			t.Fatalf("Cancel: %v", err)
		}
		assertNotice(t, w.pool, notices.BookingCancelledForPassenger, w.passengerID)
	})

	t.Run("calling off the whole departure tells everyone aboard", func(t *testing.T) {
		w := newWorld(t)
		if err := w.svc.CancelOccurrence(context.Background(), w.occurrenceID, w.driverID); err != nil {
			t.Fatalf("CancelOccurrence: %v", err)
		}
		assertNotice(t, w.pool, notices.BookingCancelledForPassenger, w.passengerID)
	})
}

// assertNotice reads the one queued push and checks it is addressed, worded and
// shaped for delivery.
func assertNotice(t *testing.T, pool *pgxpool.Pool, want notices.Event, to uuid.UUID) {
	t.Helper()

	var raw []byte
	if err := pool.QueryRow(context.Background(),
		`SELECT payload FROM outbox WHERE kind = 'push'`).Scan(&raw); err != nil {
		t.Fatalf("finding the queued notice: %v", err)
	}
	var p notices.Payload
	if err := json.Unmarshal(raw, &p); err != nil {
		t.Fatalf("the queued notice is not a notice: %v", err)
	}
	if p.Event != want {
		t.Errorf("the notice says %q, want %q", p.Event, want)
	}
	if p.RecipientID != to {
		t.Errorf("it is addressed to %s, want %s", p.RecipientID, to)
	}
	if err := p.Validate(); err != nil {
		t.Errorf("it could not be delivered: %v", err)
	}
}

// A cancellation names the departure it is about, and the request when the seat
// came from one, so the app opens the right trip and a log can be followed back
// to the request. A seat from a standing arrangement has no request, and its
// trace is the booking.
func TestACancellationNoticeNamesTheTripAndTheRequest(t *testing.T) {
	read := func(t *testing.T, w *world) map[string]any {
		t.Helper()
		var raw []byte
		if err := w.pool.QueryRow(context.Background(),
			`SELECT payload FROM outbox WHERE kind = 'push'`).Scan(&raw); err != nil {
			t.Fatalf("finding the queued notice: %v", err)
		}
		var got map[string]any
		if err := json.Unmarshal(raw, &got); err != nil {
			t.Fatal(err)
		}
		return got
	}

	t.Run("a seat that came from a request", func(t *testing.T) {
		w := newWorld(t)
		var request uuid.UUID
		if err := w.pool.QueryRow(context.Background(),
			`SELECT request_id FROM bookings WHERE id = $1`, w.fromAsk).Scan(&request); err != nil {
			t.Fatal(err)
		}
		if err := w.svc.Cancel(context.Background(), w.fromAsk, w.driverID); err != nil {
			t.Fatalf("Cancel: %v", err)
		}
		got := read(t, w)
		for field, want := range map[string]string{
			"version": "1", "booking_id": w.fromAsk.String(), "occurrence_id": w.occurrenceID.String(),
			"request_id": request.String(), "trace_id": request.String(),
		} {
			if got[field] != want {
				t.Errorf("%s = %v, want %s", field, got[field], want)
			}
		}
	})

	t.Run("calling off the departure", func(t *testing.T) {
		w := newWorld(t)
		if err := w.svc.CancelOccurrence(context.Background(), w.occurrenceID, w.driverID); err != nil {
			t.Fatalf("CancelOccurrence: %v", err)
		}
		got := read(t, w)
		if got["occurrence_id"] != w.occurrenceID.String() || got["request_id"] == nil {
			t.Errorf("notice lost the trip or the request: %v", got)
		}
	})

	t.Run("a seat from a standing arrangement", func(t *testing.T) {
		w := newWorld(t)
		if err := w.svc.Cancel(context.Background(), w.fromArrangement, w.driverID); err != nil {
			t.Fatalf("Cancel: %v", err)
		}
		got := read(t, w)
		if got["occurrence_id"] != w.secondOccurrence.String() {
			t.Errorf("occurrence_id = %v, want %s", got["occurrence_id"], w.secondOccurrence)
		}
		if _, ok := got["request_id"]; ok {
			t.Errorf("a seat with no request carries one: %v", got)
		}
		if got["trace_id"] != w.fromArrangement.String() {
			t.Errorf("trace_id = %v, want the booking %s", got["trace_id"], w.fromArrangement)
		}
	})
}
