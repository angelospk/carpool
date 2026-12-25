// Package guest is the request of somebody without an account, made on a web
// page opened from a QR at a stop.
//
// No SMS is sent. The page shows a four digit code, the driver telephones, the
// guest reads the code out, and typing it is what takes them on.
package guest

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"net/netip"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/clock"
	"carpool/internal/match"
)

var (
	ErrNotFound    = errors.New("guest: not found")
	ErrInvalid     = errors.New("guest: invalid request")
	ErrLimit       = errors.New("guest: daily limit reached")
	ErrAlreadyOpen = errors.New("guest: a request is already open")
	ErrWrongCode   = errors.New("guest: wrong code")
	ErrLocked      = errors.New("guest: too many wrong codes")
	ErrNoDeparture = errors.New("guest: no departure that can take them")
	ErrNoSeats     = errors.New("guest: no seats")
	ErrDeparted    = errors.New("guest: the trip has left")
)

// Daily limits, counted over the Athens day, which is also how long the rows
// are kept. An address is shared by a whole campus, so it gets more.
const (
	perPhoneDay  = 5
	perDeviceDay = 5
	perIPDay     = 20
	perStopDay   = 100
	maxWrongCode = 5
)

const (
	// defaultWait is how long "whoever passes" is asked when no time is given.
	defaultWait = time.Hour
	// horizon is how far ahead the page looks, and how long a request can wait.
	horizon = 12 * time.Hour
	// nearStop is how close to the stop a route must start to leave "from here".
	nearStop = 3000 // metres
)

// Service holds the guest rules.
type Service struct {
	Pool  *pgxpool.Pool
	Clock clock.Clock
	// Location is the zone days and times of day are read in.
	Location *time.Location
}

// Stop is a place with a QR.
type Stop struct {
	ID          uuid.UUID
	Slug, Label string
}

// Ride is what the page shows of a departure before anybody has agreed: the
// time, the destination, the seats and the amount. No name, no car.
type Ride struct {
	ID          uuid.UUID
	Depart      time.Time
	Destination string
	Seats       int
	// Amount is nil when the server holds no figure.
	Amount *float64
}

const amountSQL = `CASE WHEN o.pricing_mode = 'free' THEN 0 ELSE o.own_price_eur END::float8`

// takable is a departure a guest can still be put on.
func takable(now string) string {
	return `o.status IN ('scheduled','started') AND ` + match.DriveOpen("o", now) + ` AND guest_ride(o.id)`
}

func nearStopSQL(stop string) string {
	return fmt.Sprintf(`ST_DWithin(ST_StartPoint(o.route_geom)::geography,
		ST_SetSRID(ST_MakePoint(%[1]s.longitude, %[1]s.latitude), 4326)::geography, %[2]d)`, stop, nearStop)
}

func seatsLeft(now string) string {
	return `(o.seats_free - ` + match.SeatsSpokenFor("o.id", now) + `)`
}

// CreateStop makes a stop, or moves and renames the one with that slug.
func (s *Service) CreateStop(ctx context.Context, slug, label string, latitude, longitude float64) (Stop, error) {
	x := Stop{Slug: slug, Label: strings.TrimSpace(label)}
	err := s.Pool.QueryRow(ctx, `
		INSERT INTO guest_stops (slug, label, latitude, longitude) VALUES ($1, $2, $3, $4)
		ON CONFLICT (slug) DO UPDATE SET label = $2, latitude = $3, longitude = $4
		RETURNING id`, slug, x.Label, latitude, longitude).Scan(&x.ID)
	return x, err
}

// Stop reads a stop by its slug.
func (s *Service) Stop(ctx context.Context, slug string) (Stop, error) {
	x := Stop{Slug: slug}
	err := s.Pool.QueryRow(ctx, `SELECT id, label FROM guest_stops WHERE slug = $1`, slug).Scan(&x.ID, &x.Label)
	if errors.Is(err, pgx.ErrNoRows) {
		return x, ErrNotFound
	}
	return x, err
}

// Rides is what leaves from a stop and may take a guest.
func (s *Service) Rides(ctx context.Context, stop uuid.UUID) ([]Ride, error) {
	now := s.Clock.Now()
	rows, err := s.Pool.Query(ctx, `
		SELECT o.id, o.depart_earliest, t.destination_label, `+seatsLeft("$2")+`, `+amountSQL+`
		  FROM trip_occurrences o
		  JOIN route_templates t ON t.id = o.template_id
		  JOIN guest_stops s ON s.id = $1
		 WHERE `+takable("$2")+` AND `+nearStopSQL("s")+`
		   AND o.depart_earliest <= $3 AND `+seatsLeft("$2")+` > 0
		   AND t.destination_label IS NOT NULL
		 ORDER BY o.depart_earliest LIMIT 30`, stop, now, now.Add(horizon))
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (r Ride, err error) {
		err = row.Scan(&r.ID, &r.Depart, &r.Destination, &r.Seats, &r.Amount)
		return r, err
	})
}

// NewToken is the secret in a guest's page address.
func NewToken() (string, error) {
	b := make([]byte, 24)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

var tokenShape = regexp.MustCompile(`^[A-Za-z0-9_-]{32}$`)

// Code is the four digits the guest reads to the driver. It comes out of the
// token, so it can be shown again without being stored.
func Code(token string) string {
	sum := sha256.Sum256([]byte("guest-code:" + token))
	return fmt.Sprintf("%04d", binary.BigEndian.Uint64(sum[:8])%10000)
}

func digest(v string) []byte { h := sha256.Sum256([]byte(v)); return h[:] }

func codeDigest(tokenHash []byte, code string) []byte {
	return digest(string(tokenHash) + code)
}

var (
	phoneShape = regexp.MustCompile(`^\+[1-9][0-9]{7,14}$`)
	phoneNoise = strings.NewReplacer(" ", "", "-", "", ".", "", "(", "", ")", "")
)

// Phone reads a number as people type it: spaces, 00 for +, or a bare Greek
// mobile.
func Phone(v string) (string, bool) {
	v = phoneNoise.Replace(strings.TrimSpace(v))
	switch {
	case strings.HasPrefix(v, "00"):
		v = "+" + v[2:]
	case len(v) == 10 && strings.HasPrefix(v, "69"):
		v = "+30" + v
	}
	return v, phoneShape.MatchString(v)
}

// Input is what the form sends.
type Input struct {
	Stop, Token         string
	Name, Phone, Device string
	IP, Destination     string
	Ride                *uuid.UUID
	Wait                *time.Time
	Seats               int
}

func short(v string, limit int) bool {
	n := utf8.RuneCountInString(v)
	return n > 0 && n <= limit
}

// Create files a request. The token is the caller's, from NewToken, because the
// page shows its code before the request is sent.
func (s *Service) Create(ctx context.Context, in Input) error {
	now := s.Clock.Now()
	phone, ok := Phone(in.Phone)
	in.Name, in.Destination = strings.TrimSpace(in.Name), strings.TrimSpace(in.Destination)
	ip, ipErr := netip.ParseAddr(in.IP)
	if !ok || !tokenShape.MatchString(in.Token) || in.Device == "" || ipErr != nil ||
		!short(in.Name, 40) || in.Seats < 1 || in.Seats > 4 {
		return ErrInvalid
	}
	stop, err := s.Stop(ctx, in.Stop)
	if err != nil {
		return err
	}

	expires := now.Add(defaultWait)
	if in.Wait != nil {
		expires = *in.Wait
	}
	if in.Ride != nil {
		rides, err := s.Rides(ctx, stop.ID)
		if err != nil {
			return err
		}
		i := slices.IndexFunc(rides, func(r Ride) bool { return r.ID == *in.Ride })
		if i < 0 {
			return ErrNoDeparture
		}
		if rides[i].Seats < in.Seats {
			return ErrNoSeats
		}
		in.Destination = rides[i].Destination
		if in.Wait == nil || rides[i].Depart.Before(expires) {
			expires = rides[i].Depart
		}
	}
	if !short(in.Destination, 80) || !expires.After(now) || expires.After(now.Add(horizon)) {
		return ErrInvalid
	}

	ph, dh := digest(phone), digest(in.Device)
	local := now.In(s.Location)
	day := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, s.Location)

	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// Every count below is read and then written past, so each thing counted is
	// held for the length of the transaction. Sorted, so two requests cannot
	// take the same pair in opposite orders.
	keys := []string{"guest:p:" + hex.EncodeToString(ph), "guest:d:" + hex.EncodeToString(dh),
		"guest:i:" + ip.String(), "guest:s:" + stop.ID.String()}
	slices.Sort(keys)
	for _, k := range keys {
		if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, k); err != nil {
			return err
		}
	}
	// A request nobody answered must not hold its owner's one open slot.
	if _, err := tx.Exec(ctx, `
		UPDATE guest_requests SET status = 'expired'
		 WHERE (phone_hash = $1 OR device_hash = $2) AND status IN ('open','contacted') AND expires_at <= $3`,
		ph, dh, now); err != nil {
		return err
	}
	var open bool
	var byPhone, byDevice, byIP, byStop int
	if err := tx.QueryRow(ctx, `
		SELECT EXISTS (SELECT 1 FROM guest_requests
		                WHERE (phone_hash = $1 OR device_hash = $2) AND status IN ('open','contacted')),
		       (SELECT count(*) FROM guest_requests WHERE phone_hash = $1 AND created_at >= $5),
		       (SELECT count(*) FROM guest_requests WHERE device_hash = $2 AND created_at >= $5),
		       (SELECT count(*) FROM guest_requests WHERE ip = $3 AND created_at >= $5),
		       (SELECT count(*) FROM guest_requests WHERE stop_id = $4 AND created_at >= $5)`,
		ph, dh, ip.String(), stop.ID, day).Scan(&open, &byPhone, &byDevice, &byIP, &byStop); err != nil {
		return err
	}
	switch {
	case open:
		return ErrAlreadyOpen
	case byPhone >= perPhoneDay, byDevice >= perDeviceDay, byIP >= perIPDay, byStop >= perStopDay:
		return ErrLimit
	}
	var id uuid.UUID
	if err := tx.QueryRow(ctx, `
		INSERT INTO guest_requests (token_hash, code_hash, stop_id, phone, phone_hash, device_hash, ip,
		                            guest_name, destination, seats, ride_id, created_at, expires_at)
		VALUES ($1, $13, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12) RETURNING id`,
		digest(in.Token), stop.ID, phone, ph, dh, ip.String(), in.Name, in.Destination, in.Seats,
		in.Ride, now, expires, codeDigest(digest(in.Token), Code(in.Token))).Scan(&id); err != nil {
		return err
	}
	if err := notify(ctx, tx, id, now); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
