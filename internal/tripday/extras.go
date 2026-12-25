package tripday

import (
	"context"
	"fmt"

	"github.com/google/uuid"
)

// Seat is what the day of the trip adds to one booking, for the person looking:
// the passenger for their own, or the driver for each.
type Seat struct {
	Booking, Passenger uuid.UUID
	Board              Words
	PlateConfirmed     bool
	// ComeToYouM is set while the driver is coming to the passenger.
	ComeToYouM *int
	// TrustMarked is whether the caller already vouched for the other person on
	// this trip.
	TrustMarked bool
	// ToPointM is how far the passenger is from the pickup, for the driver; nil
	// when not shared or not fresh.
	ToPointM *int
}

// Seats returns, by passenger id, the seats on the trip the caller may see.
func (s *Service) Seats(ctx context.Context, occurrence, userID uuid.UUID) (map[uuid.UUID]Seat, error) {
	rows, err := s.Pool.Query(ctx, `
		SELECT b.id, b.passenger_id, t.driver_id = $2, b.come_to_you_m,
		       ST_Y(b.pickup_point), ST_X(b.pickup_point),
		       EXISTS (SELECT 1 FROM plate_confirmations c
		                WHERE c.booking_id = b.id AND c.plate = v.plate AND c.matches),
		       EXISTS (SELECT 1 FROM trust_marks m
		                WHERE m.by_user = $2 AND m.occurrence_id = o.id
		                  AND m.user_id = CASE WHEN t.driver_id = $2 THEN b.passenger_id ELSE t.driver_id END)
		  FROM bookings b
		  JOIN trip_occurrences o ON o.id = b.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id
		  JOIN vehicles v ON v.id = o.vehicle_id
		 WHERE b.occurrence_id = $1 AND b.status IN ('confirmed','completed')
		   AND (b.passenger_id = $2 OR t.driver_id = $2)`, occurrence, userID)
	if err != nil {
		return nil, fmt.Errorf("tripday: reading the seats: %w", err)
	}
	defer rows.Close()

	out := map[uuid.UUID]Seat{}
	type point struct{ lat, lon float64 }
	pickups := map[uuid.UUID]point{}
	var driving bool
	for rows.Next() {
		var s Seat
		var p point
		if err := rows.Scan(&s.Booking, &s.Passenger, &driving, &s.ComeToYouM, &p.lat, &p.lon,
			&s.PlateConfirmed, &s.TrustMarked); err != nil {
			return nil, fmt.Errorf("tripday: reading a seat: %w", err)
		}
		s.Board = WordsFor(s.Booking)
		out[s.Passenger] = s
		pickups[s.Passenger] = p
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("tripday: reading the seats: %w", err)
	}
	if !driving {
		return out, nil
	}
	seen, err := s.positions(ctx, occurrence, userID)
	if err != nil {
		return nil, err
	}
	for id, p := range seen {
		if seat, ok := out[id]; ok {
			m := metres(p.Lat, p.Lon, pickups[id].lat, pickups[id].lon)
			seat.ToPointM = &m
			out[id] = seat
		}
	}
	return out, nil
}
