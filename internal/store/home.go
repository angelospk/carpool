package store

import (
	"context"
	"fmt"
	"sort"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// dbReader is what a read needs of the database: a pool, or the transaction a
// read that must be consistent runs in. The reads that the home screen shares
// with other screens take this rather than a pool, so that it can hand them its
// transaction; a function that reached for the pool on its own would read from
// a different moment than the rest of the answer.
type dbReader interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

// Home is everything the home screen shows, read at one moment: the next trip,
// the questions waiting on the user, and the request they are waiting on.
type Home struct {
	ServerTime time.Time
	User       HomeUser
	// NextTrip is nil when the user is on no coming trip.
	NextTrip *HomeTrip
	// PendingActions are the asks waiting for this user as a driver, soonest to
	// lapse first. Never nil.
	PendingActions []PendingAsk
	// OpenRequest is the passenger's request that is still being looked after
	// (open or asking), the one whose window comes first. Nil when none is.
	OpenRequest *RequestStatus
}

// HomeUser is the user the home was read for, and nothing more of them.
type HomeUser struct {
	ID   uuid.UUID
	Name string
}

// HomeTrip is the next trip as a card. It carries labels and times, never a
// phone, a plate or a coordinate: the trip screen hands those out, to the
// people on the trip, when they open it.
type HomeTrip struct {
	OccurrenceID uuid.UUID
	Role         TripRole
	// Status is one of the six words of ResolveRequestStatus, for this user.
	Status string
	// RequestID and BookingID name the passenger's own seat. Nil for a driver,
	// and RequestID is also nil for a seat that came from a standing arrangement.
	RequestID, BookingID         *uuid.UUID
	DepartEarliest, DepartLatest time.Time
	// PickupAt is the scheduled time of the stop that matters to this user: their
	// own pickup for a passenger, the next pickup on the road for a driver. Nil
	// when there is none.
	PickupAt         *time.Time
	PickupLabel      string
	DestinationLabel string
	// DriverName and the car are the passenger's driver; nil for a driver.
	DriverName, CarModel, CarColor *string
	// Seats is the seats this passenger holds, or the seats the driver offers.
	Seats          int
	SeatsFree      int
	PassengerCount int
	PriceEUR       *float64
	ConfirmedByMe  bool
}

// LoadHome reads the home screen in one read-only repeatable-read transaction.
// Every part of the answer comes from the same snapshot, so an accept that
// lands in the middle shows up in all of it or in none of it: never as a
// request that is no longer being asked beside a trip that is not there yet.
//
// An error in any part is an error for the whole. Nothing is filled in with an
// empty value on the way: a screen that says "nothing planned" because a query
// failed is a passenger who misses their ride.
func LoadHome(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, now time.Time) (Home, error) {
	tx, err := pool.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return Home{}, fmt.Errorf("store: home: begin: %w", err)
	}
	// A read-only transaction has nothing to undo; this releases it.
	defer func() { _ = tx.Rollback(ctx) }()

	h, err := loadHome(ctx, tx, userID, now)
	if err != nil {
		return Home{}, err
	}
	if err := tx.Commit(ctx); err != nil {
		return Home{}, fmt.Errorf("store: home: commit: %w", err)
	}
	return h, nil
}

func loadHome(ctx context.Context, db dbReader, userID uuid.UUID, now time.Time) (Home, error) {
	h := Home{ServerTime: now}
	if err := db.QueryRow(ctx, `SELECT id, name FROM users WHERE id = $1`, userID).
		Scan(&h.User.ID, &h.User.Name); err != nil {
		return Home{}, fmt.Errorf("store: home: reading the user: %w", err)
	}

	trips, err := UpcomingTrips(ctx, db, userID, now)
	if err != nil {
		return Home{}, err
	}
	sort.SliceStable(trips, func(i, j int) bool {
		if !trips[i].DepartEarliest.Equal(trips[j].DepartEarliest) {
			return trips[i].DepartEarliest.Before(trips[j].DepartEarliest)
		}
		return trips[i].OccurrenceID.String() < trips[j].OccurrenceID.String()
	})

	h.PendingActions, err = PendingAsks(ctx, db, userID, now)
	if err != nil {
		return Home{}, err
	}

	waiting, err := ReadWaitingRequests(ctx, db, userID, now)
	if err != nil {
		return Home{}, err
	}
	if len(waiting) > 0 {
		h.OpenRequest = &waiting[0]
	}

	if len(trips) > 0 {
		h.NextTrip, err = loadHomeTrip(ctx, db, userID, trips[0], h.PendingActions, now)
		if err != nil {
			return Home{}, err
		}
	}
	return h, nil
}

// loadHomeTrip fills the card for one trip. The state is decided by the
// functions that decide it elsewhere: ResolveRequestStatus for a seat, and
// resolveDriverTrip for a departure; the time of the stop by tripStops, the
// computation the trip screen shows both sides.
func loadHomeTrip(
	ctx context.Context, db dbReader, userID uuid.UUID, trip Trip, asks []PendingAsk, now time.Time,
) (*HomeTrip, error) {
	out := &HomeTrip{
		OccurrenceID:   trip.OccurrenceID,
		Role:           trip.Role,
		DepartEarliest: trip.DepartEarliest,
		DepartLatest:   trip.DepartLatest,
		SeatsFree:      trip.SeatsFree,
	}

	var (
		seatsTotal, passengers int
		occurrenceStatus       string
		endsAt                 time.Time
		routeOrigin, routeDest string
		anyDriverConfirmed     bool

		driverName, carModel, carColor *string

		bookingID, requestID *uuid.UUID
		bookingStatus        *string
		bookingSeats         *int
		bookingPrice         *float64
		passengerConfirmed   *bool
		requestDestination   *string
	)
	err := db.QueryRow(ctx, `
		SELECT o.seats_total, o.status, `+tripEndsAt("o")+`,
		       coalesce(t.origin_label, ''), coalesce(t.destination_label, ''),
		       (SELECT count(*) FROM bookings x
		         WHERE x.occurrence_id = o.id AND x.status IN ('confirmed','completed')),
		       EXISTS (SELECT 1 FROM bookings x
		                WHERE x.occurrence_id = o.id AND x.status IN ('confirmed','completed')
		                  AND x.driver_confirmed),
		       du.name, dp.car_model, dp.car_color,
		       b.id, b.request_id, b.status, b.seats, b.price_eur::float8, b.passenger_confirmed,
		       rr.destination_label
		FROM trip_occurrences o
		JOIN route_templates t ON t.id = o.template_id
		JOIN users du          ON du.id = t.driver_id
		LEFT JOIN driver_profiles dp ON dp.user_id = t.driver_id
		LEFT JOIN bookings b
		       ON b.occurrence_id = o.id AND b.passenger_id = $2 AND b.status IN ('confirmed','completed')
		LEFT JOIN ride_requests rr ON rr.id = b.request_id
		WHERE o.id = $1`, trip.OccurrenceID, userID).Scan(
		&seatsTotal, &occurrenceStatus, &endsAt, &routeOrigin, &routeDest, &passengers, &anyDriverConfirmed,
		&driverName, &carModel, &carColor,
		&bookingID, &requestID, &bookingStatus, &bookingSeats, &bookingPrice, &passengerConfirmed,
		&requestDestination)
	if err != nil {
		return nil, fmt.Errorf("store: home: reading trip %s: %w", trip.OccurrenceID, err)
	}
	out.PassengerCount = passengers
	out.PickupLabel, out.DestinationLabel = routeOrigin, routeDest

	stops, err := tripStops(ctx, db, trip.OccurrenceID, userID, trip.Role)
	if err != nil {
		return nil, err
	}

	switch trip.Role {
	case RolePassenger:
		if bookingID == nil || bookingStatus == nil {
			return nil, fmt.Errorf("store: home: %w: trip %s lists a seat that is not there",
				ErrRequestInconsistent, trip.OccurrenceID)
		}
		resolved, err := ResolveRequestStatus(RequestStatusRow{
			ID:               *bookingID,
			RequestStatus:    "matched",
			BookingID:        bookingID,
			OccurrenceID:     &trip.OccurrenceID,
			BookingStatus:    bookingStatus,
			OccurrenceStatus: &occurrenceStatus,
		}, now)
		if err != nil {
			return nil, err
		}
		out.Status = resolved.Status
		out.RequestID, out.BookingID = requestID, bookingID
		out.DriverName, out.CarModel, out.CarColor = driverName, carModel, carColor
		out.PriceEUR = bookingPrice
		if bookingSeats != nil {
			out.Seats = *bookingSeats
		}
		out.ConfirmedByMe = passengerConfirmed != nil && *passengerConfirmed
		if requestDestination != nil {
			out.DestinationLabel = *requestDestination
		}
		for _, s := range stops {
			if s.Kind == "pickup" && s.Mine {
				out.PickupAt = s.At
				if s.Label != nil {
					out.PickupLabel = *s.Label
				}
				break
			}
		}

	case RoleDriver:
		pending := 0
		for _, a := range asks {
			if a.OccurrenceID == trip.OccurrenceID {
				pending++
			}
		}
		out.Status = resolveDriverTrip(occurrenceStatus, passengers, pending, endsAt, now)
		out.Seats = seatsTotal
		out.ConfirmedByMe = anyDriverConfirmed
		for _, s := range stops {
			if s.Kind == "pickup" && s.At != nil && !s.At.Before(now) {
				out.PickupAt = s.At
				if s.Label != nil {
					out.PickupLabel = *s.Label
				}
				break
			}
		}
	}
	return out, nil
}

// resolveDriverTrip is the state of a departure for the driver who offers it.
// A passenger already aboard keeps it matched however many more are asking; the
// asking itself is in the pending actions.
func resolveDriverTrip(occurrenceStatus string, bookings, pending int, endsAt, now time.Time) string {
	switch {
	case occurrenceStatus == "cancelled":
		return RequestCancelled
	case occurrenceStatus == "completed":
		return RequestCompleted
	case bookings > 0:
		return RequestMatched
	case pending > 0:
		return RequestAsking
	case !endsAt.After(now):
		return RequestExpired
	default:
		return RequestOpen
	}
}
