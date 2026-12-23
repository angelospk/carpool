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
	OriginLon        float64
	OriginLat        float64
	DestLon          float64
	DestLat          float64
	WindowStart      time.Time
	WindowEnd        time.Time
	Seats            int
	// AskExpiresAt is set only while somebody is being asked.
	AskExpiresAt *time.Time
	// DriverName and DepartEarliest identify the driver being asked or matched.
	DriverName     *string
	DepartEarliest *time.Time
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
	OriginLon        float64
	OriginLat        float64
	DestLon          float64
	DestLat          float64
	WindowStart      time.Time
	WindowEnd        time.Time
	Seats            int
	BookingID        *uuid.UUID
	OccurrenceID     *uuid.UUID
	BookingStatus    *string
	OccurrenceStatus *string
	BookedDriverName *string
	BookedDepart     *time.Time
	// AskExpiresAt is the live ask's deadline: a pending matcher ask on a trip
	// that can still run, with its deadline after now. Nil otherwise.
	AskExpiresAt      *time.Time
	AskDriverName     *string
	AskDepart         *time.Time
	LastBookingStatus *string
}

// requestStatusSelect reads the rows ResolveRequestStatus decides on, for any
// set of requests the caller's WHERE picks. $1 is the one instant that serves
// the whole answer; the WHERE brings the rest of its own parameters.
const requestStatusSelect = `
		SELECT
		    r.id,
		    r.status,
		    r.origin_label,
		    r.destination_label,
		    ST_X(r.origin),
		    ST_Y(r.origin),
		    ST_X(r.destination),
		    ST_Y(r.destination),
		    r.window_start,
		    r.window_end,
		    r.seats,
		    b.id,
		    b.occurrence_id,
		    b.status,
		    o.status,
		    bdu.name,
		    o.depart_earliest,
		    a.expires_at,
		    a.driver_name,
		    a.depart_earliest,
		    last_booking.status
		FROM ride_requests r
		LEFT JOIN bookings b
		       ON b.request_id = r.id
		      AND b.passenger_id = r.passenger_id
		      AND b.status IN ('confirmed', 'completed')
		LEFT JOIN trip_occurrences o
		       ON o.id = b.occurrence_id
		LEFT JOIN route_templates bt
		       ON bt.id = o.template_id
		LEFT JOIN users bdu
		       ON bdu.id = bt.driver_id
		LEFT JOIN LATERAL (
		    SELECT pending.expires_at, adu.name AS driver_name, candidate.depart_earliest
		    FROM asks pending
		    JOIN trip_occurrences candidate
		      ON candidate.id = pending.occurrence_id
		    JOIN route_templates ct
		      ON ct.id = candidate.template_id
		    JOIN users adu
		      ON adu.id = ct.driver_id
		    WHERE pending.request_id = r.id
		      AND pending.status = 'pending'
		      AND pending.offered_by = 'matcher'
		      AND pending.expires_at > $1
		      AND candidate.status IN ('scheduled', 'started')
		      AND adu.status = 'active'
		      AND NOT EXISTS (
		          SELECT 1 FROM blocks bl
		          WHERE (bl.blocker_id = ct.driver_id AND bl.blocked_id = r.passenger_id)
		             OR (bl.blocker_id = r.passenger_id AND bl.blocked_id = ct.driver_id)
		      )
		    ORDER BY pending.expires_at, pending.id
		    LIMIT 1
		) a ON true
		LEFT JOIN LATERAL (
		    SELECT previous.status
		    FROM bookings previous
		    WHERE previous.request_id = r.id
		      AND previous.passenger_id = r.passenger_id
		      AND r.status = 'matched'
		    ORDER BY previous.created_at DESC, previous.id DESC
		    LIMIT 1
		) last_booking ON true`

type rowScanner interface{ Scan(dest ...any) error }

func scanRequestStatusRow(from rowScanner) (RequestStatusRow, error) {
	var row RequestStatusRow
	err := from.Scan(
		&row.ID, &row.RequestStatus, &row.OriginLabel, &row.DestinationLabel,
		&row.OriginLon, &row.OriginLat, &row.DestLon, &row.DestLat,
		&row.WindowStart, &row.WindowEnd, &row.Seats,
		&row.BookingID, &row.OccurrenceID, &row.BookingStatus, &row.OccurrenceStatus,
		&row.BookedDriverName, &row.BookedDepart,
		&row.AskExpiresAt, &row.AskDriverName, &row.AskDepart, &row.LastBookingStatus,
	)
	return row, err
}

// ReadRequestStatus returns the request if it is the passenger's. One `now`
// serves the whole answer, so an ask expiring and a window closing are judged
// against the same instant.
func ReadRequestStatus(
	ctx context.Context, q dbReader, requestID, passengerID uuid.UUID, now time.Time,
) (RequestStatus, error) {
	row, err := scanRequestStatusRow(q.QueryRow(ctx, requestStatusSelect+`
		WHERE r.id = $2
		  AND r.passenger_id = $3`,
		now, requestID, passengerID))
	if errors.Is(err, pgx.ErrNoRows) {
		return RequestStatus{}, ErrRequestNotFound
	}
	if err != nil {
		return RequestStatus{}, fmt.Errorf("reading request %s: %w", requestID, err)
	}
	return ResolveRequestStatus(row, now)
}

// ReadWaitingRequests is the passenger's requests that are still being looked
// after, as ResolveRequestStatus says they are: open or asking, soonest window
// first. A request the row still calls open whose ask has since been answered,
// or whose seat is taken, is not among them.
func ReadWaitingRequests(
	ctx context.Context, q dbReader, passengerID uuid.UUID, now time.Time,
) ([]RequestStatus, error) {
	rows, err := q.Query(ctx, requestStatusSelect+`
		WHERE r.passenger_id = $2
		  AND r.status IN ('open', 'asking')
		  AND r.window_end > $1
		ORDER BY r.window_start, r.id`,
		now, passengerID)
	if err != nil {
		return nil, fmt.Errorf("reading waiting requests: %w", err)
	}
	defer rows.Close()

	out := []RequestStatus{}
	for rows.Next() {
		row, err := scanRequestStatusRow(rows)
		if err != nil {
			return nil, fmt.Errorf("reading waiting requests: %w", err)
		}
		got, err := ResolveRequestStatus(row, now)
		if err != nil {
			return nil, err
		}
		if got.Status == RequestOpen || got.Status == RequestAsking {
			out = append(out, got)
		}
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("reading waiting requests: %w", err)
	}
	return out, nil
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
		OriginLon:        row.OriginLon,
		OriginLat:        row.OriginLat,
		DestLon:          row.DestLon,
		DestLat:          row.DestLat,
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
		out.DriverName = row.AskDriverName
		out.DepartEarliest = row.AskDepart
	}
	if out.Status == RequestMatched || out.Status == RequestCompleted {
		out.BookingID = row.BookingID
		out.OccurrenceID = row.OccurrenceID
		out.DriverName = row.BookedDriverName
		out.DepartEarliest = row.BookedDepart
	}
	return out, nil
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}
