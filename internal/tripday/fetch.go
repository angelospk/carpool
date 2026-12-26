package tripday

import (
	"context"
	"fmt"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/notices"
)

// ComeToYou is the driver saying they will drive to where the passenger is. It
// returns how far the passenger would have walked. Saying it again changes
// nothing and tells nobody.
func (s *Service) ComeToYou(ctx context.Context, userID, booking uuid.UUID) (int, error) {
	b, err := load(ctx, s.Pool, booking, false)
	if err != nil {
		return 0, err
	}
	if b.driver != userID || !b.held() {
		return 0, ErrNotFound
	}
	if b.tripStatus == "cancelled" || b.ended {
		return 0, ErrNotNow
	}
	if b.comeToYou != nil {
		return *b.comeToYou, nil
	}
	seen, err := s.positions(ctx, b.occurrence, userID)
	if err != nil {
		return 0, err
	}
	p, ok := seen[b.passenger]
	if !ok {
		return 0, ErrNotShared
	}
	walk := metres(p.Lat, p.Lon, b.pickupLat, b.pickupLon)
	err = s.tx(ctx, func(tx pgx.Tx) error {
		now, err := load(ctx, tx, booking, true)
		if err != nil {
			return err
		}
		if !now.held() {
			return ErrNotFound
		}
		if now.tripStatus == "cancelled" || now.ended {
			return ErrNotNow
		}
		if now.comeToYou != nil {
			walk = *now.comeToYou
			return nil
		}
		if _, err := tx.Exec(ctx, `UPDATE bookings SET come_to_you_m = $2 WHERE id = $1`, booking, walk); err != nil {
			return fmt.Errorf("recording it: %w", err)
		}
		return s.notify(ctx, tx, notices.DriverComing, now.passenger, now,
			"driver_coming:"+booking.String()+":"+strconv.FormatInt(s.Now().UnixNano(), 10))
	})
	return walk, err
}

// CancelComeToYou takes it back. The passenger was told to stay where they are,
// so they are told to go to the pickup after all.
func (s *Service) CancelComeToYou(ctx context.Context, userID, booking uuid.UUID) error {
	return s.tx(ctx, func(tx pgx.Tx) error {
		b, err := load(ctx, tx, booking, true)
		if err != nil {
			return err
		}
		if b.driver != userID || !b.held() {
			return ErrNotFound
		}
		if b.comeToYou == nil {
			return nil
		}
		if _, err := tx.Exec(ctx, `UPDATE bookings SET come_to_you_m = NULL WHERE id = $1`, booking); err != nil {
			return fmt.Errorf("cancelling it: %w", err)
		}
		return s.notify(ctx, tx, notices.DriverNotComing, b.passenger, b,
			"driver_not_coming:"+booking.String()+":"+strconv.FormatInt(s.Now().UnixNano(), 10))
	})
}
