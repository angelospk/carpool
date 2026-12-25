package tripday

import (
	"context"
	"fmt"

	"github.com/google/uuid"

	"carpool/internal/live"
)

// ConfirmPlate records what the passenger saw on the car. The first answer for
// a seat and a plate stands. Not before the trip's window: nobody has seen the
// car yet. After it they still may, having got in.
func (s *Service) ConfirmPlate(ctx context.Context, userID, booking uuid.UUID, matches bool) error {
	b, err := load(ctx, s.Pool, booking, false)
	if err != nil {
		return err
	}
	if b.passenger != userID || (b.status != "confirmed" && b.status != "completed") {
		return ErrNotFound
	}
	opens, _ := live.WindowOf(b.earliest, b.latest, b.routeMin)
	if b.tripStatus == "cancelled" || s.Now().Before(opens) {
		return ErrNotNow
	}
	if _, err := s.Pool.Exec(ctx, `
		INSERT INTO plate_confirmations (booking_id, vehicle_id, passenger_id, plate, matches, created_at)
		VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (booking_id, plate) DO NOTHING`,
		b.id, b.vehicle, userID, b.plate, matches, s.Now()); err != nil {
		return fmt.Errorf("tripday: recording the plate: %w", err)
	}
	return nil
}
