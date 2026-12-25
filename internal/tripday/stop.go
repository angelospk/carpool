package tripday

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/notices"
	"carpool/internal/places"
	"carpool/internal/store"
)

// maxStopM is how far a place to get out may be and still be worth naming.
const maxStopM = 10000

// Stop is a place nearby to get out at.
type Stop struct {
	Label string  `json:"label"`
	Lat   float64 `json:"lat"`
	Lon   float64 `json:"lon"`
}

// RequestStop is «Θέλω να κατέβω»: the driver is told once, and the passenger
// is given the nearest meeting point to where the car is now. Nil when nobody's
// position is known or nothing is near. Asking again answers the same.
func (s *Service) RequestStop(ctx context.Context, userID, booking uuid.UUID) (*Stop, error) {
	b, err := load(ctx, s.Pool, booking, false)
	if err != nil {
		return nil, err
	}
	if b.passenger != userID || !b.held() {
		return nil, ErrNotFound
	}
	// Under way, or within its window.
	if b.tripStatus == "cancelled" || !b.open(s.Now()) && (!b.driving || b.ended) {
		return nil, ErrNotNow
	}
	if stop, asked, err := s.stored(ctx, booking); err != nil || asked {
		return stop, err
	}
	stop, err := s.nearbyStop(ctx, b)
	if err != nil {
		return nil, err
	}
	var label *string
	var lat, lon *float64
	if stop != nil {
		label, lat, lon = &stop.Label, &stop.Lat, &stop.Lon
	}
	err = s.tx(ctx, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `
			INSERT INTO stop_requests (booking_id, label, lat, lon, created_at)
			VALUES ($1, $2, $3, $4, $5) ON CONFLICT (booking_id) DO NOTHING`,
			booking, label, lat, lon, s.Now())
		if err != nil || tag.RowsAffected() == 0 {
			return err
		}
		return s.notify(ctx, tx, notices.StopRequested, b.driver, b, "stop_requested:"+booking.String())
	})
	if err != nil {
		return nil, err
	}
	stop, _, err = s.stored(ctx, booking)
	return stop, err
}

func (s *Service) stored(ctx context.Context, booking uuid.UUID) (stop *Stop, asked bool, err error) {
	rows, err := s.Pool.Query(ctx, `SELECT label, lat, lon FROM stop_requests WHERE booking_id = $1`, booking)
	if err != nil {
		return nil, false, fmt.Errorf("tripday: reading the stop: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var label *string
		var lat, lon *float64
		if err := rows.Scan(&label, &lat, &lon); err != nil {
			return nil, false, fmt.Errorf("tripday: reading the stop: %w", err)
		}
		asked = true
		if label != nil && lat != nil && lon != nil {
			stop = &Stop{Label: *label, Lat: *lat, Lon: *lon}
		}
	}
	return stop, asked, rows.Err()
}

// nearbyStop takes the car's position from the driver's phone, or from the
// passenger's own when the driver shares none.
func (s *Service) nearbyStop(ctx context.Context, b seat) (*Stop, error) {
	at, ok, err := s.where(ctx, b)
	if err != nil || !ok {
		return nil, err
	}
	p, ok, err := store.NearestMeetingPoint(ctx, s.Pool, at[0], at[1])
	if err != nil || !ok || metres(at[0], at[1], p.Lat, p.Lon) > maxStopM {
		return nil, err
	}
	name := p.Name
	if name == "" {
		place, _ := places.ByID(p.PlaceID)
		name = place.Name
	}
	return &Stop{Label: name, Lat: p.Lat, Lon: p.Lon}, nil
}

func (s *Service) where(ctx context.Context, b seat) (at [2]float64, ok bool, err error) {
	seen, err := s.positions(ctx, b.occurrence, b.passenger)
	if err != nil {
		return at, false, err
	}
	if p, ok := seen[b.driver]; ok {
		return [2]float64{p.Lat, p.Lon}, true, nil
	}
	mine, err := s.positions(ctx, b.occurrence, b.driver)
	if err != nil {
		return at, false, err
	}
	p, ok := mine[b.passenger]
	return [2]float64{p.Lat, p.Lon}, ok, nil
}
