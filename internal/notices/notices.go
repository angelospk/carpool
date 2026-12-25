// Package notices is the wire contract for the notifications the app sends:
// what happened, and who is being told.
//
// It exists because that contract was broken and nobody noticed. Six places
// enqueued a push describing an event, the dispatcher inferred the recipient
// from which ids happened to be present in the payload, and the two shapes had
// nothing in common — so every cancellation notice ever queued was
// dead-lettered as "payload names no recipient". Nobody was told their ride had
// been called off, on any of the four paths that call one off. Every producer
// test asserted the row was enqueued; none asserted it could be delivered.
//
// So the payload is built here, by a constructor that refuses to build an
// incomplete one, and read back here by the only thing that decides who gets
// told. A producer cannot hand-roll a shape the dispatcher cannot read, because
// producers no longer hand-roll shapes.
//
// The Greek words a person actually reads are not here. They belong with the
// consumer, in internal/dispatch, so that adding an event and forgetting to say
// anything is a compile-time hole rather than a silent one.
package notices

import (
	"encoding/json"
	"fmt"
	"time"

	"github.com/google/uuid"

	"carpool/internal/outbox"
)

// Event names what happened. It is the whole of what decides who is told and
// what they read, which is why it travels in the payload rather than being
// guessed at from the fields around it.
type Event string

const (
	// AskCreated reaches a driver: somebody on their road wants a seat, and the
	// offer is theirs to answer.
	AskCreated Event = "ask_created"
	// BookingConfirmed reaches the passenger whose request a driver accepted.
	BookingConfirmed Event = "booking_confirmed"

	// BookingCancelledForPassenger is a seat that no longer exists, told to the
	// person who was going to sit in it. A driver calling off the departure,
	// their account closing, and their being suspended all reach the passenger
	// as the same fact, and the notice says the fact rather than guessing at
	// the reason.
	BookingCancelledForPassenger Event = "booking_cancelled_for_passenger"
	// BookingCancelledForDriver is the other direction: somebody who had a seat
	// is not coming, and it is free again.
	BookingCancelledForDriver Event = "booking_cancelled_for_driver"

	// DriveRetimed reaches a passenger with a seat: the driver has said the
	// minute they are leaving, so the time to be at the road has moved.
	DriveRetimed Event = "drive_retimed"
	// DriveNudge reaches a driver shortly before a departure they asked to be
	// reminded about, when somebody on their road could be picked up. It says
	// how many and nothing about who.
	DriveNudge Event = "drive_nudge"
	// PassengerHere reaches a driver on a drive: a passenger is at the pickup.
	PassengerHere Event = "passenger_here"
	// MeetingProposed reaches a passenger whose driver proposed another place
	// to meet.
	MeetingProposed Event = "meeting_proposed"
	// Announced reaches somebody a person chose to tell about their route or
	// their search, before anybody is matched.
	Announced Event = "announced"
	// WatchHit reaches somebody whose radar found a ride.
	WatchHit Event = "watch_hit"
	// RuleAccepted reaches a driver whose own rule said yes for them.
	RuleAccepted Event = "rule_accepted"
	// StopRequested reaches a driver: a passenger wants to get out.
	StopRequested Event = "stop_requested"
	// DriverComing reaches a passenger whose driver will drive to where they
	// are, and DriverNotComing takes that back.
	DriverComing    Event = "driver_coming"
	DriverNotComing Event = "driver_not_coming"
	// GuestWaiting reaches a driver who could take somebody waiting at a stop,
	// and GuestCancelled the one who had taken them.
	GuestWaiting   Event = "guest_waiting"
	GuestCancelled Event = "guest_cancelled"
)

// All is every event a producer can emit, and the reason a new one cannot be
// added without the dispatcher's test noticing that nobody wrote its words.
func All() []Event {
	return []Event{
		AskCreated,
		BookingConfirmed,
		BookingCancelledForPassenger,
		BookingCancelledForDriver,
		DriveRetimed,
		DriveNudge,
		PassengerHere,
		MeetingProposed,
		Announced,
		WatchHit,
		RuleAccepted,
		StopRequested,
		DriverComing,
		DriverNotComing,
		GuestWaiting,
		GuestCancelled,
	}
}

// Payload is the wire shape. RecipientID is who is told; the id that follows is
// what they are being told about, and which one is present depends on the
// event.
type Payload struct {
	// Version is the contract the payload was built under. Rows queued before
	// there was one have none, and are still read.
	Version     string    `json:"version,omitempty"`
	Event       Event     `json:"event"`
	RecipientID uuid.UUID `json:"recipient_id"`

	// Pointers, so that the one this event does not use is absent from the JSON
	// rather than present and zero. omitempty cannot drop a uuid.UUID — it is an
	// array, and an array of zeroes is not empty — so a value type here would
	// put "booking_id":"00000000-…" on every arrangement notice, and the app
	// would be handed an id to a booking that does not exist.
	// RequestID and TraceID tie a booking's notices to the request that began
	// it. A seat from a standing arrangement has no request, and is traced by
	// its booking.
	RequestID    *uuid.UUID `json:"request_id,omitempty"`
	TraceID      *uuid.UUID `json:"trace_id,omitempty"`
	BookingID    *uuid.UUID `json:"booking_id,omitempty"`
	OccurrenceID *uuid.UUID `json:"occurrence_id,omitempty"`
	AskID        *uuid.UUID `json:"ask_id,omitempty"`
	// GuestID is the request from a stop a guest notice is about.
	GuestID *uuid.UUID `json:"guest_id,omitempty"`
	// Count is how many people a nudge is about.
	Count int `json:"count,omitempty"`
	// DetourMin is the minutes an ask costs the driver, and Drive marks an ask
	// on a drive, which is answered from the notification itself.
	DetourMin float64 `json:"detour_min,omitempty"`
	Drive     bool    `json:"drive,omitempty"`
	// Text is what an announcement says, written when it was sent so that it
	// is exactly what the sender was shown.
	Text string `json:"text,omitempty"`
}

// Validate refuses a payload that could not be delivered to anybody, or that
// names an event nothing knows how to say.
//
// A zero uuid is refused as firmly as a missing field: JSON turns an absent
// recipient into uuid.Nil rather than an error, and a notification addressed to
// nobody is exactly the failure this package exists to stop.
func (p Payload) Validate() error {
	switch p.Event {
	case "":
		return fmt.Errorf("notices: the payload names no event")
	case BookingCancelledForPassenger, BookingCancelledForDriver, BookingConfirmed, DriveRetimed, PassengerHere,
		StopRequested, DriverComing, DriverNotComing:
		if p.BookingID == nil || *p.BookingID == uuid.Nil {
			return fmt.Errorf("notices: %s names no booking", p.Event)
		}
	case DriveNudge:
		if p.OccurrenceID == nil || *p.OccurrenceID == uuid.Nil {
			return fmt.Errorf("notices: %s names no departure", p.Event)
		}
		if p.Count < 1 {
			return fmt.Errorf("notices: %s is about nobody", p.Event)
		}
	case Announced:
		if p.Text == "" {
			return fmt.Errorf("notices: %s says nothing", p.Event)
		}
	case MeetingProposed:
		if p.RequestID == nil || *p.RequestID == uuid.Nil {
			return fmt.Errorf("notices: %s names no request", p.Event)
		}
	case WatchHit:
		if p.OccurrenceID == nil || *p.OccurrenceID == uuid.Nil {
			return fmt.Errorf("notices: %s names no departure", p.Event)
		}
	case GuestWaiting, GuestCancelled:
		if p.GuestID == nil || *p.GuestID == uuid.Nil || p.OccurrenceID == nil || *p.OccurrenceID == uuid.Nil {
			return fmt.Errorf("notices: %s names no guest or departure", p.Event)
		}
	case AskCreated, RuleAccepted:
		if p.AskID == nil || *p.AskID == uuid.Nil {
			return fmt.Errorf("notices: %s names no ask", p.Event)
		}
	default:
		return fmt.Errorf("notices: unknown event %q", p.Event)
	}
	if p.RecipientID == uuid.Nil {
		return fmt.Errorf("notices: %s names no recipient", p.Event)
	}
	return nil
}

// Trip is what a booking notice says it is about beyond the booking itself: the
// departure, and the request the seat came from. Request is nil for a seat that
// came from a standing arrangement.
type Trip struct {
	Occurrence uuid.UUID
	Request    *uuid.UUID
}

// BookingCancelled builds the notice for a seat that has gone, when the caller
// knows only the booking. The dispatcher fills in the departure and the request
// from the booking before the phone sees it.
//
// The idempotency key is the booking rather than the booking and the audience,
// because only one side of a booking is ever told: whoever did not do the
// cancelling. A booking cancelled twice is a booking that was already not
// confirmed the second time.
func BookingCancelled(event Event, recipient, booking uuid.UUID) (outbox.Message, error) {
	return BookingCancelledOn(event, recipient, booking, Trip{})
}

// BookingCancelledOn is BookingCancelled for a caller that holds the departure
// and the request, and so writes them into the notice.
func BookingCancelledOn(event Event, recipient, booking uuid.UUID, trip Trip) (outbox.Message, error) {
	if event != BookingCancelledForPassenger && event != BookingCancelledForDriver {
		return outbox.Message{}, fmt.Errorf("notices: %q is not a cancellation", event)
	}
	p := Payload{Event: event, RecipientID: recipient, BookingID: &booking, RequestID: trip.Request}
	if trip.Occurrence != uuid.Nil {
		p.OccurrenceID = &trip.Occurrence
	}
	return message(p, "booking_cancelled:"+booking.String())
}

// Confirmation builds the notice that a driver accepted. It names the
// departure and the request as well as the booking, because the app opens the
// trip from them and a confirmation that names only the booking cannot be
// opened at all. The key is the booking, so a retried accept tells once.
func Confirmation(passenger, booking, occurrence, request uuid.UUID) (outbox.Message, error) {
	if occurrence == uuid.Nil || request == uuid.Nil {
		return outbox.Message{}, fmt.Errorf("notices: %s names no departure or request", BookingConfirmed)
	}
	return message(Payload{Event: BookingConfirmed, RecipientID: passenger, BookingID: &booking,
		OccurrenceID: &occurrence, RequestID: &request},
		"booking_confirmed:"+booking.String())
}

// Ask builds the notice that a driver has an offer to answer. detourMin
// is what the driver is told it costs, and drive marks an offer on a drive,
// which is answered from the notification. One per ask.
func Ask(driver, ask, occurrence, request uuid.UUID, detourMin float64, drive bool) (outbox.Message, error) {
	if occurrence == uuid.Nil || request == uuid.Nil {
		return outbox.Message{}, fmt.Errorf("notices: %s names no departure or request", AskCreated)
	}
	return message(Payload{Event: AskCreated, RecipientID: driver, AskID: &ask,
		OccurrenceID: &occurrence, RequestID: &request, DetourMin: detourMin, Drive: drive},
		"ask:"+ask.String())
}

// Announce builds the message a person sends to their own about a route or a
// search. One per ride per recipient.
func Announce(recipient, ride uuid.UUID, text string) (outbox.Message, error) {
	return message(Payload{Event: Announced, RecipientID: recipient, Text: text},
		"announced:"+ride.String()+":"+recipient.String())
}

// Proposal builds the notice for a passenger whose driver proposed another
// place to meet. Each proposal is its own message.
func Proposal(passenger, proposal, request uuid.UUID) (outbox.Message, error) {
	if request == uuid.Nil {
		return outbox.Message{}, fmt.Errorf("notices: %s names no request", MeetingProposed)
	}
	return message(Payload{Event: MeetingProposed, RecipientID: passenger, RequestID: &request},
		"proposal:"+proposal.String())
}

// Retimed builds the notice for a passenger whose driver has pinned the
// departure. The minute is in the key, so a driver changing their mind twice
// tells the passenger twice and a retried request tells them once.
func Retimed(recipient, booking uuid.UUID, departs time.Time) (outbox.Message, error) {
	return message(Payload{Event: DriveRetimed, RecipientID: recipient, BookingID: &booking},
		fmt.Sprintf("drive_retimed:%s:%d", booking, departs.Unix()))
}

// Nudge builds the notice that somebody on a driver's road is waiting. One per
// departure, whatever happens after.
func Nudge(driver, occurrence uuid.UUID, count int) (outbox.Message, error) {
	return message(Payload{Event: DriveNudge, RecipientID: driver, OccurrenceID: &occurrence, Count: count},
		"drive_nudge:"+occurrence.String())
}

// Here builds the notice that a passenger is at the pickup. Once per seat.
func Here(driver, booking uuid.UUID) (outbox.Message, error) {
	return message(Payload{Event: PassengerHere, RecipientID: driver, BookingID: &booking},
		"passenger_here:"+booking.String())
}

// Watch builds the notice that a radar watch found a ride.
func Watch(recipient, watch, occurrence uuid.UUID) (outbox.Message, error) {
	return message(Payload{Event: WatchHit, RecipientID: recipient, OccurrenceID: &occurrence},
		"watch_hit:"+watch.String()+":"+occurrence.String())
}

// RuleSaidYes builds the notice that a driver's rule said yes. One per ask.
func RuleSaidYes(driver, ask uuid.UUID) (outbox.Message, error) {
	return message(Payload{Event: RuleAccepted, RecipientID: driver, AskID: &ask},
		"rule_accepted:"+ask.String())
}

// OnTrip builds a notice about one seat on the day of the trip.
func OnTrip(event Event, recipient, booking, occurrence uuid.UUID, key string) (outbox.Message, error) {
	if event != StopRequested && event != DriverComing && event != DriverNotComing {
		return outbox.Message{}, fmt.Errorf("notices: %q is not about the day of a trip", event)
	}
	return message(Payload{Event: event, RecipientID: recipient, BookingID: &booking,
		OccurrenceID: &occurrence}, key)
}

// Waiting builds the notice that somebody at a stop could get in this
// departure. One per request and driver.
func Waiting(driver, guest, occurrence uuid.UUID) (outbox.Message, error) {
	return message(Payload{Event: GuestWaiting, RecipientID: driver, GuestID: &guest, OccurrenceID: &occurrence},
		"guest_waiting:"+guest.String()+":"+driver.String())
}

// GuestGone builds the notice that a guest the driver took on is not coming.
func GuestGone(driver, guest, occurrence uuid.UUID) (outbox.Message, error) {
	return message(Payload{Event: GuestCancelled, RecipientID: driver, GuestID: &guest, OccurrenceID: &occurrence},
		"guest_cancelled:"+guest.String())
}

func message(p Payload, key string) (outbox.Message, error) {
	p.Version = "1"
	// One correlation id for the life of a booking: the request that began it,
	// or the booking itself when there was no request.
	switch {
	case p.RequestID != nil:
		p.TraceID = p.RequestID
	case p.BookingID != nil:
		p.TraceID = p.BookingID
	}
	if err := p.Validate(); err != nil {
		return outbox.Message{}, err
	}
	raw, err := json.Marshal(p)
	if err != nil {
		return outbox.Message{}, fmt.Errorf("notices: encoding %s: %w", p.Event, err)
	}
	return outbox.Message{Kind: "push", Payload: raw, IdempotencyKey: key}, nil
}
