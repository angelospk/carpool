package store

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// The state of one passenger's request, said once. The app used to work it out
// by comparing the request list with the trip list, matching on names and
// times; a similar trip on another day was enough to open the wrong one. The
// answer is derived from the rows that already exist (no new state is stored)
// and nothing else decides it.
//
// Six words describe the passenger's own journey: open, asking, matched,
// cancelled, expired, completed.
const (
	RequestOpen      = "open"
	RequestAsking    = "asking"
	RequestMatched   = "matched"
	RequestCancelled = "cancelled"
	RequestExpired   = "expired"
	RequestCompleted = "completed"
)

var (
	// ErrRequestNotFound is a request that does not exist or belongs to somebody
	// else. The two are not told apart, so this cannot be used to find out what
	// other people are asking for.
	ErrRequestNotFound = errors.New("no such request")
	// ErrRequestInconsistent is rows that cannot all be true at once: a request
	// marked matched with no booking behind it, or a confirmed seat on a trip
	// that was cancelled. It is a server fault to report, not a state to guess.
	ErrRequestInconsistent = errors.New("request data is inconsistent")
)

// RequestStatus is one request as the passenger should see it.
type RequestStatus struct {
	ID               uuid.UUID
	Status           string
	OriginLabel      *string
	DestinationLabel *string
	WindowStart      time.Time
	WindowEnd        time.Time
	Seats            int
	// AskExpiresAt is set only while somebody is being asked.
	AskExpiresAt *time.Time
	// BookingID and OccurrenceID name the exact seat, set only when there is one.
	BookingID    *uuid.UUID
	OccurrenceID *uuid.UUID
}

// RequestStatusRow is what the query reads, before it becomes a status.
type RequestStatusRow struct {
	ID               uuid.UUID
	RequestStatus    string
	OriginLabel      *string
	DestinationLabel *string
	WindowStart      time.Time
	WindowEnd        time.Time
	Seats            int
	BookingID        *uuid.UUID
	OccurrenceID     *uuid.UUID
	BookingStatus    *string
	OccurrenceStatus *string
	// AskExpiresAt is the live ask's deadline: a pending matcher ask on a trip
	// that can still run, with its deadline after now. Nil otherwise.
	AskExpiresAt      *time.Time
	LastBookingStatus *string
}

type requestStatusQuerier interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

// ReadRequestStatus returns the request if it is the passenger's. One `now`
// serves the whole answer, so an ask expiring and a window closing are judged
// against the same instant.
func ReadRequestStatus(
	ctx context.Context, q requestStatusQuerier, requestID, passengerID uuid.UUID, now time.Time,
) (RequestStatus, error) {
	var row RequestStatusRow
	err := q.QueryRow(ctx, `
		SELECT
		    r.id,
		    r.status,
		    r.origin_label,
		    r.destination_label,
		    r.window_start,
		    r.window_end,
		    r.seats,
		    b.id,
		    b.occurrence_id,
		    b.status,
		    o.status,
		    a.expires_at,
		    last_booking.status
		FROM ride_requests r
		LEFT JOIN bookings b
		       ON b.request_id = r.id
		      AND b.passenger_id = r.passenger_id
		      AND b.status IN ('confirmed', 'completed')
		LEFT JOIN trip_occurrences o
		       ON o.id = b.occurrence_id
		LEFT JOIN LATERAL (
		    SELECT pending.expires_at
		    FROM asks pending
		    JOIN trip_occurrences candidate
		      ON candidate.id = pending.occurrence_id
		    WHERE pending.request_id = r.id
		      AND pending.status = 'pending'
		      AND pending.offered_by = 'matcher'
		      AND pending.expires_at > $3
		      AND candidate.status IN ('scheduled', 'started')
		    ORDER BY pending.expires_at, pending.id
		    LIMIT 1
		) a ON true
		LEFT JOIN LATERAL (
		    SELECT previous.status
		    FROM bookings previous
		    WHERE previous.request_id = r.id
		      AND previous.passenger_id = r.passenger_id
		    ORDER BY previous.created_at DESC, previous.id DESC
		    LIMIT 1
		) last_booking ON true
		WHERE r.id = $1
		  AND r.passenger_id = $2`,
		requestID, passengerID, now,
	).Scan(
		&row.ID, &row.RequestStatus, &row.OriginLabel, &row.DestinationLabel,
		&row.WindowStart, &row.WindowEnd, &row.Seats,
		&row.BookingID, &row.OccurrenceID, &row.BookingStatus, &row.OccurrenceStatus,
		&row.AskExpiresAt, &row.LastBookingStatus,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return RequestStatus{}, ErrRequestNotFound
	}
	if err != nil {
		return RequestStatus{}, fmt.Errorf("reading request %s: %w", requestID, err)
	}
	return ResolveRequestStatus(row, now)
}

// ResolveRequestStatus is the one place the six states are decided. The order
// matters: a live booking beats any older cancellation (a second driver took
// over; a late notice about the first booking lands on today's truth), and a
// lapsed ask counts as nothing before the sweeper has moved its row.
func ResolveRequestStatus(row RequestStatusRow, now time.Time) (RequestStatus, error) {
	out := RequestStatus{
		ID:               row.ID,
		OriginLabel:      row.OriginLabel,
		DestinationLabel: row.DestinationLabel,
		WindowStart:      row.WindowStart,
		WindowEnd:        row.WindowEnd,
		Seats:            row.Seats,
	}
	bookingStatus := deref(row.BookingStatus)

	switch {
	case bookingStatus == "completed":
		out.Status = RequestCompleted
	case bookingStatus == "confirmed":
		// A confirmed seat on a trip that is not there is a fault, not a seat.
		if row.OccurrenceStatus == nil || *row.OccurrenceStatus == "cancelled" {
			return RequestStatus{}, fmt.Errorf("%w: request %s has a confirmed booking on a missing or cancelled trip",
				ErrRequestInconsistent, row.ID)
		}
		out.Status = RequestMatched
	case row.RequestStatus == "cancelled":
		out.Status = RequestCancelled
	case row.RequestStatus == "expired":
		out.Status = RequestExpired
	case row.RequestStatus == "matched":
		// Matched with no live booking: the driver (or the passenger) cancelled
		// and the job that reopens the request has not run yet.
		switch deref(row.LastBookingStatus) {
		case "cancelled_by_driver", "cancelled_by_passenger", "no_show":
			out.Status = RequestCancelled
		default:
			return RequestStatus{}, fmt.Errorf("%w: request %s is matched and has no booking to say with whom",
				ErrRequestInconsistent, row.ID)
		}
	case row.AskExpiresAt != nil && row.AskExpiresAt.After(now):
		out.Status = RequestAsking
	case !row.WindowEnd.After(now):
		out.Status = RequestExpired
	default:
		out.Status = RequestOpen
	}

	if out.Status == RequestAsking {
		out.AskExpiresAt = row.AskExpiresAt
	}
	if out.Status == RequestMatched || out.Status == RequestCompleted {
		out.BookingID = row.BookingID
		out.OccurrenceID = row.OccurrenceID
	}
	return out, nil
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}
