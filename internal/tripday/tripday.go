// Package tripday holds the rules of the day of a trip: the two words and the
// plate at the kerb, asking to get out, the driver coming to the passenger, and
// one person vouching that another is who they say.
package tripday

import (
	"context"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/live"
	"carpool/internal/notices"
	"carpool/internal/outbox"
)

var (
	// ErrNotFound is a booking that is not there, or not the caller's to act on.
	// One error for both, so ids cannot be probed.
	ErrNotFound = errors.New("tripday: no such booking")
	// ErrNotNow means it is not the time of the trip for this.
	ErrNotNow = errors.New("tripday: not at this time")
	// ErrNotShared means the passenger has shared no position recently.
	ErrNotShared = errors.New("tripday: the passenger has not shared a position")
)

// freshPoint is how old a passenger's position may be and still say how far
// they are from the pickup.
const freshPoint = 5 * time.Minute

// Service runs the rules. Live may be nil, and then no position is known.
type Service struct {
	Pool *pgxpool.Pool
	Now  func() time.Time
	Live *live.Service
}

// Words are the two halves of the phrase at the kerb: the passenger says Say,
// the driver answers Answer. An adjective and a noun, both neuter, so that the
// two join into one thing that can be pictured.
type Words struct {
	Say    string `json:"say"`
	Answer string `json:"answer"`
}

var (
	says = []string{"γαλάζιο", "κόκκινο", "πράσινο", "κίτρινο", "άσπρο", "μαύρο", "χρυσό", "μικρό",
		"μεγάλο", "παλιό", "καινούριο", "στρογγυλό", "ζεστό", "κρύο", "ήσυχο", "γλυκό"}
	answers = []string{"καράβι", "σπίτι", "δέντρο", "ποτάμι", "βουνό", "τραπέζι", "ποδήλατο", "λουλούδι",
		"σύννεφο", "νησί", "μήλο", "ψωμί", "κλειδί", "καπέλο", "φεγγάρι", "πουλί"}
)

// WordsFor gives a booking its phrase. Worked out from the id rather than
// stored, so it is the same every time it is asked.
func WordsFor(booking uuid.UUID) Words {
	sum := sha256.Sum256(booking[:])
	return Words{
		Say:    says[binary.BigEndian.Uint32(sum[0:4])%uint32(len(says))],
		Answer: answers[binary.BigEndian.Uint32(sum[4:8])%uint32(len(answers))],
	}
}

// seat is a booking as the rules need it.
type seat struct {
	id, occurrence, passenger, driver, vehicle uuid.UUID
	status, tripStatus, plate                  string
	earliest, latest                           time.Time
	routeMin                                   int
	driving, ended                             bool
	pickupLat, pickupLon                       float64
	comeToYou                                  *int
}

func (s seat) held() bool { return s.status == "confirmed" }

// open is whether live sharing is open for the trip at now.
func (s seat) open(now time.Time) bool {
	opens, closes := live.WindowOf(s.earliest, s.latest, s.routeMin)
	return s.tripStatus != "cancelled" && !now.Before(opens) && now.Before(closes)
}

type queryer interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

// load reads a booking; lock holds its row until the transaction ends.
func load(ctx context.Context, q queryer, booking uuid.UUID, lock bool) (seat, error) {
	suffix := ""
	if lock {
		suffix = " FOR UPDATE OF b"
	}
	var s seat
	err := q.QueryRow(ctx, `
		SELECT b.id, o.id, b.passenger_id, t.driver_id, v.id, b.status, o.status, v.plate,
		       o.depart_earliest, o.depart_latest, o.route_min,
		       o.drive_set_at IS NOT NULL, o.drive_ended_at IS NOT NULL,
		       ST_Y(b.pickup_point), ST_X(b.pickup_point), b.come_to_you_m
		  FROM bookings b
		  JOIN trip_occurrences o ON o.id = b.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id
		  JOIN vehicles v ON v.id = o.vehicle_id
		 WHERE b.id = $1`+suffix, booking).Scan(
		&s.id, &s.occurrence, &s.passenger, &s.driver, &s.vehicle, &s.status, &s.tripStatus, &s.plate,
		&s.earliest, &s.latest, &s.routeMin, &s.driving, &s.ended,
		&s.pickupLat, &s.pickupLon, &s.comeToYou)
	if errors.Is(err, pgx.ErrNoRows) {
		return seat{}, ErrNotFound
	}
	if err != nil {
		return seat{}, fmt.Errorf("tripday: loading the booking: %w", err)
	}
	return s, nil
}

// positions are the fresh positions userID may see on the trip. Who sees whom,
// and when, is the live service's rule and not repeated here.
func (s *Service) positions(ctx context.Context, occurrence, userID uuid.UUID) (map[uuid.UUID]live.Position, error) {
	out := map[uuid.UUID]live.Position{}
	if s.Live == nil {
		return out, nil
	}
	list, err := s.Live.Visible(ctx, occurrence, userID)
	if errors.Is(err, live.ErrNotOnTrip) {
		return out, nil
	}
	if err != nil {
		return nil, err
	}
	for _, p := range list {
		if s.Now().Sub(p.ObservedAt) <= freshPoint {
			out[p.UserID] = p
		}
	}
	return out, nil
}

// metres is the straight line between two places.
func metres(lat1, lon1, lat2, lon2 float64) int {
	const r = 6371000.0
	rad := func(d float64) float64 { return d * math.Pi / 180 }
	a := math.Pow(math.Sin(rad(lat2-lat1)/2), 2) +
		math.Cos(rad(lat1))*math.Cos(rad(lat2))*math.Pow(math.Sin(rad(lon2-lon1)/2), 2)
	return int(math.Round(2 * r * math.Asin(math.Sqrt(a))))
}

// WalkMinutes is a walk at 70 metres a minute, rounded up.
func WalkMinutes(m int) int { return (m + 69) / 70 }

func (s *Service) tx(ctx context.Context, f func(pgx.Tx) error) error {
	if err := pgx.BeginFunc(ctx, s.Pool, f); err != nil {
		return fmt.Errorf("tripday: %w", err)
	}
	return nil
}

func (s *Service) notify(ctx context.Context, tx pgx.Tx, event notices.Event, to uuid.UUID, b seat, key string) error {
	msg, err := notices.OnTrip(event, to, b.id, b.occurrence, key)
	if err != nil {
		return err
	}
	return outbox.Enqueue(ctx, tx, msg, s.Now())
}
