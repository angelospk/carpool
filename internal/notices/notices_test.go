package notices_test

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/google/uuid"

	"carpool/internal/notices"
	"carpool/internal/outbox"
)

// A notice that could not be delivered must not be buildable.
//
// This is where the guarantee actually lives. The dispatcher refusing a broken
// payload only tells somebody at delivery time, hours after the transaction
// that should have caught it; a constructor that will not return one means the
// producer's own error path runs while there is still a transaction to roll
// back.
func TestANoticeNobodyCouldReceiveIsNotBuilt(t *testing.T) {
	someone, something := uuid.New(), uuid.New()

	cases := map[string]func() error{
		"a cancellation addressed to nobody": func() error {
			_, err := notices.BookingCancelled(notices.BookingCancelledForPassenger, uuid.Nil, something)
			return err
		},
		"a cancellation about no booking": func() error {
			_, err := notices.BookingCancelled(notices.BookingCancelledForDriver, someone, uuid.Nil)
			return err
		},
		"an arrangement notice addressed to nobody": func() error {
			_, err := notices.Arrangement(notices.ArrangementApproved, uuid.Nil, something)
			return err
		},
		"an arrangement notice about no arrangement": func() error {
			_, err := notices.Arrangement(notices.ArrangementRequested, someone, uuid.Nil)
			return err
		},
		"an event that is not a cancellation, built as one": func() error {
			_, err := notices.BookingCancelled(notices.ArrangementApproved, someone, something)
			return err
		},
		"an event nothing has ever heard of": func() error {
			_, err := notices.Arrangement("συνέβη κάτι", someone, something)
			return err
		},
	}

	for name, build := range cases {
		t.Run(name, func(t *testing.T) {
			if err := build(); err == nil {
				t.Fatal("it was built and would have been queued")
			}
		})
	}
}

// The id an event does not use has to be absent from the wire, not present and
// zero: uuid.UUID is an array, omitempty cannot drop it, and an app handed
// "booking_id":"00000000-…" would follow it to a booking nobody ever made.
func TestANoticeCarriesOnlyTheIdItsEventUses(t *testing.T) {
	cancellation, err := notices.BookingCancelled(
		notices.BookingCancelledForPassenger, uuid.New(), uuid.New())
	if err != nil {
		t.Fatalf("BookingCancelled: %v", err)
	}
	arrangement, err := notices.Arrangement(notices.ArrangementApproved, uuid.New(), uuid.New())
	if err != nil {
		t.Fatalf("Arrangement: %v", err)
	}

	for _, tc := range []struct{ raw, absent string }{
		{string(cancellation.Payload), "arrangement_id"},
		{string(arrangement.Payload), "booking_id"},
	} {
		if strings.Contains(tc.raw, tc.absent) {
			t.Errorf("%s carries a %s", tc.raw, tc.absent)
		}
	}
}

// And what a constructor builds is what the dispatcher reads back, which is the
// half of the contract that was broken: the two sides now share this type
// rather than each having their own idea of the field names.
func TestWhatIsBuiltIsWhatIsRead(t *testing.T) {
	recipient, booking := uuid.New(), uuid.New()
	msg, err := notices.BookingCancelled(notices.BookingCancelledForDriver, recipient, booking)
	if err != nil {
		t.Fatalf("BookingCancelled: %v", err)
	}
	if msg.Kind != "push" {
		t.Errorf("queued as %q", msg.Kind)
	}
	if msg.IdempotencyKey != "booking_cancelled:"+booking.String() {
		t.Errorf("keyed %q", msg.IdempotencyKey)
	}

	var p notices.Payload
	if err := json.Unmarshal(msg.Payload, &p); err != nil {
		t.Fatalf("unmarshalling what was built: %v", err)
	}
	if err := p.Validate(); err != nil {
		t.Fatalf("what was built does not survive the round trip: %v", err)
	}
	if p.Event != notices.BookingCancelledForDriver || p.RecipientID != recipient {
		t.Errorf("came back as %s to %s", p.Event, p.RecipientID)
	}
	if p.BookingID == nil || *p.BookingID != booking {
		t.Errorf("came back naming %v, want %s", p.BookingID, booking)
	}
}

// The four booking notices carry one contract: every id the app needs to open
// the right screen, built once here so no producer hand-rolls a subset of them.
// The bug this closes: the passenger's confirmation named a booking and a
// request but not the departure, so the app could not open the trip.
func TestTheBookingNoticesCarryTheWholeContract(t *testing.T) {
	recipient, request, booking, occurrence, ask := uuid.New(), uuid.New(), uuid.New(), uuid.New(), uuid.New()
	detour := 4.0

	confirmed, err := notices.Confirmation(recipient, booking, occurrence, request)
	if err != nil {
		t.Fatalf("BookingConfirmed: %v", err)
	}
	cancelled, err := notices.BookingCancelledOn(notices.BookingCancelledForDriver, recipient, booking,
		notices.Trip{Occurrence: occurrence, Request: &request})
	if err != nil {
		t.Fatalf("BookingCancelledOn: %v", err)
	}
	asked, err := notices.Ask(recipient, ask, occurrence, request, detour, true)
	if err != nil {
		t.Fatalf("AskCreated: %v", err)
	}

	cases := []struct {
		name string
		msg  outbox.Message
		key  string
		want map[string]string
	}{
		{"confirmed", confirmed, "booking_confirmed:" + booking.String(), map[string]string{
			"version": "1", "event": "booking_confirmed", "recipient_id": recipient.String(),
			"request_id": request.String(), "booking_id": booking.String(),
			"occurrence_id": occurrence.String(), "trace_id": request.String(),
		}},
		{"cancelled", cancelled, "booking_cancelled:" + booking.String(), map[string]string{
			"version": "1", "event": "booking_cancelled_for_driver", "recipient_id": recipient.String(),
			"request_id": request.String(), "booking_id": booking.String(),
			"occurrence_id": occurrence.String(), "trace_id": request.String(),
		}},
		{"asked", asked, "ask:" + ask.String(), map[string]string{
			"version": "1", "event": "ask_created", "recipient_id": recipient.String(),
			"request_id": request.String(), "ask_id": ask.String(),
			"occurrence_id": occurrence.String(), "trace_id": request.String(),
		}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if tc.msg.IdempotencyKey != tc.key {
				t.Errorf("keyed %q, want %q", tc.msg.IdempotencyKey, tc.key)
			}
			var got map[string]any
			if err := json.Unmarshal(tc.msg.Payload, &got); err != nil {
				t.Fatal(err)
			}
			for k, v := range tc.want {
				if got[k] != v {
					t.Errorf("%s = %v, want %s (payload %s)", k, got[k], v, tc.msg.Payload)
				}
			}
		})
	}
}

// A confirmation or an offer that cannot name its departure and request is the
// bug itself, so it is not built.
func TestABookingNoticeThatCannotNameItsTripIsNotBuilt(t *testing.T) {
	a, b, c, d := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	for name, build := range map[string]func() error{
		"a confirmation with no departure": func() error {
			_, err := notices.Confirmation(a, b, uuid.Nil, d)
			return err
		},
		"a confirmation with no request": func() error {
			_, err := notices.Confirmation(a, b, c, uuid.Nil)
			return err
		},
		"an ask with no departure": func() error {
			_, err := notices.Ask(a, b, uuid.Nil, d, 3, false)
			return err
		},
		"an ask for nobody": func() error {
			_, err := notices.Ask(uuid.Nil, b, c, d, 3, false)
			return err
		},
	} {
		t.Run(name, func(t *testing.T) {
			if err := build(); err == nil {
				t.Fatal("it was built and would have been queued")
			}
		})
	}
}
