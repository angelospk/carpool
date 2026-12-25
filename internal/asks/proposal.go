package asks

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/geo"
	"carpool/internal/notices"
	"carpool/internal/outbox"
)

// MaxProposalWalkM is how far from where the passenger asked to be picked up a
// driver may propose to meet.
const MaxProposalWalkM = 3000

// proposalAnswerTime is the least a passenger gets to say yes or no.
const proposalAnswerTime = 15 * time.Minute

var (
	// ErrProposalChanged means the point being answered is no longer the one
	// on the table.
	ErrProposalChanged = errors.New("asks: that meeting point was replaced or withdrawn")
	// ErrPointTooFar means the proposed point is further than a walk.
	ErrPointTooFar = errors.New("asks: the meeting point is too far from the passenger")
	// ErrPointDoesNotFit means the car cannot go by the point within what the
	// driver agreed to. The ask stays as it was.
	ErrPointDoesNotFit = errors.New("asks: the car cannot go by that point")
)

// pickupOverride is an agreed meeting point to book instead of the ask's own.
type pickupOverride struct {
	proposalID uuid.UUID
	point      geo.Point
}

// Propose puts a meeting point on a pending ask and tells the passenger.
func (s *Service) Propose(ctx context.Context, askID, driverID uuid.UUID, point geo.Point, label string) error {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("asks: begin: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var (
		requestID, passengerID, asker uuid.UUID
		status, offeredBy             string
		expires, departs, now         time.Time
		walk                          float64
	)
	now = s.clock.Now()
	err = tx.QueryRow(ctx, `
		SELECT a.request_id, rr.passenger_id, t.driver_id, a.status, a.offered_by, a.expires_at, o.depart_earliest,
		       ST_Distance(rr.origin::geography, ST_SetSRID(ST_MakePoint($2, $3), 4326)::geography)
		  FROM asks a
		  JOIN ride_requests rr ON rr.id = a.request_id
		  JOIN trip_occurrences o ON o.id = a.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id
		 WHERE a.id = $1
		 FOR UPDATE OF a`, askID, point.Lon, point.Lat).
		Scan(&requestID, &passengerID, &asker, &status, &offeredBy, &expires, &departs, &walk)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrAskNotFound
	}
	if err != nil {
		return fmt.Errorf("asks: loading ask: %w", err)
	}
	switch {
	case asker != driverID || offeredBy != offeredByMatcher:
		return ErrNotYours
	case status != "pending":
		return ErrAskNotPending
	case !now.Before(expires):
		return ErrAskExpired
	case walk > MaxProposalWalkM:
		return ErrPointTooFar
	}

	var proposalID uuid.UUID
	if err := tx.QueryRow(ctx, `
		INSERT INTO ask_proposals (ask_id, point, label, created_at)
		VALUES ($1, ST_SetSRID(ST_MakePoint($2, $3), 4326), $4, $5)
		ON CONFLICT (ask_id) DO UPDATE
		   SET id = gen_random_uuid(), point = EXCLUDED.point, label = EXCLUDED.label, created_at = EXCLUDED.created_at
		RETURNING id`, askID, point.Lon, point.Lat, label, now).Scan(&proposalID); err != nil {
		return fmt.Errorf("asks: saving the meeting point: %w", err)
	}
	// The passenger gets time to answer, never past the departure.
	if _, err := tx.Exec(ctx, `UPDATE asks SET expires_at = GREATEST(expires_at, LEAST($2::timestamptz, $3::timestamptz))
		 WHERE id = $1`, askID, now.Add(proposalAnswerTime), departs); err != nil {
		return fmt.Errorf("asks: holding the ask open: %w", err)
	}
	notice, err := notices.Proposal(passengerID, proposalID, requestID)
	if err != nil {
		return fmt.Errorf("asks: building the notice: %w", err)
	}
	if err := outbox.Enqueue(ctx, tx, notice, now); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("asks: commit: %w", err)
	}
	return nil
}

// AcceptProposal is the passenger agreeing to the point: the driver already
// said yes to it, so the seat is booked there and then, at no more than the
// price that was offered.
func (s *Service) AcceptProposal(ctx context.Context, requestID, passengerID, proposalID uuid.UUID) (uuid.UUID, error) {
	var (
		askID, driverID uuid.UUID
		override        = pickupOverride{proposalID: proposalID}
	)
	err := s.pool.QueryRow(ctx, `
		SELECT a.id, t.driver_id, ST_X(p.point), ST_Y(p.point)
		  FROM ask_proposals p
		  JOIN asks a ON a.id = p.ask_id
		  JOIN ride_requests rr ON rr.id = a.request_id
		  JOIN trip_occurrences o ON o.id = a.occurrence_id
		  JOIN route_templates t ON t.id = o.template_id
		 WHERE p.id = $1 AND rr.id = $2 AND rr.passenger_id = $3`, proposalID, requestID, passengerID).
		Scan(&askID, &driverID, &override.point.Lon, &override.point.Lat)
	if errors.Is(err, pgx.ErrNoRows) {
		var own bool
		if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM ride_requests WHERE id = $1 AND passenger_id = $2)`,
			requestID, passengerID).Scan(&own); err != nil {
			return uuid.Nil, fmt.Errorf("asks: reading the request: %w", err)
		}
		if !own {
			return uuid.Nil, ErrAskNotFound
		}
		return uuid.Nil, ErrProposalChanged
	}
	if err != nil {
		return uuid.Nil, fmt.Errorf("asks: loading the meeting point: %w", err)
	}
	return s.acceptAt(ctx, askID, driverID, &override)
}

// RejectProposal takes the point off the table. The ask stays with the driver,
// who may still say yes to the original pickup or propose another.
func (s *Service) RejectProposal(ctx context.Context, requestID, passengerID uuid.UUID) error {
	var own bool
	if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM ride_requests WHERE id = $1 AND passenger_id = $2)`,
		requestID, passengerID).Scan(&own); err != nil {
		return fmt.Errorf("asks: reading the request: %w", err)
	}
	if !own {
		return ErrAskNotFound
	}
	if _, err := s.pool.Exec(ctx, `DELETE FROM ask_proposals p USING asks a
		 WHERE a.id = p.ask_id AND a.request_id = $1`, requestID); err != nil {
		return fmt.Errorf("asks: removing the meeting point: %w", err)
	}
	return nil
}
