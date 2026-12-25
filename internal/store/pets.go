package store

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Pet is the card a person fills in once about the animal that travels with
// them.
type Pet struct {
	Species string
	Size    string
	Name    string
	Caged   bool
	Note    string
}

// ReadPet returns the card, or pgx.ErrNoRows when there is none.
func ReadPet(ctx context.Context, q dbReader, userID uuid.UUID) (Pet, error) {
	var p Pet
	err := q.QueryRow(ctx, `SELECT species, size, name, caged, note FROM pets WHERE user_id = $1`, userID).
		Scan(&p.Species, &p.Size, &p.Name, &p.Caged, &p.Note)
	if err != nil {
		return Pet{}, fmt.Errorf("store: reading the pet: %w", err)
	}
	return p, nil
}

// SavePet writes the card, replacing any there was.
func SavePet(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, p Pet) error {
	if _, err := pool.Exec(ctx, `
		INSERT INTO pets (user_id, species, size, name, caged, note)
		VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (user_id) DO UPDATE SET species = EXCLUDED.species, size = EXCLUDED.size,
			name = EXCLUDED.name, caged = EXCLUDED.caged, note = EXCLUDED.note, updated_at = now()`,
		userID, p.Species, p.Size, p.Name, p.Caged, p.Note); err != nil {
		return fmt.Errorf("store: saving the pet: %w", err)
	}
	return nil
}

// DeletePet forgets the card. Deleting none is not an error.
func DeletePet(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID) error {
	if _, err := pool.Exec(ctx, `DELETE FROM pets WHERE user_id = $1`, userID); err != nil {
		return fmt.Errorf("store: deleting the pet: %w", err)
	}
	return nil
}

// Asked is one driver a request was put to.
type Asked struct {
	Status   string // pending, accepted, declined, expired or cancelled
	DepartAt time.Time
}

// AskedDrivers lists them in the order they were asked. A pending ask past its
// expiry reads as expired, whether or not the sweeper has come round.
func AskedDrivers(ctx context.Context, pool *pgxpool.Pool, requestID uuid.UUID, now time.Time) ([]Asked, error) {
	rows, err := pool.Query(ctx, `
		SELECT CASE WHEN a.status = 'pending' AND a.expires_at <= $2 THEN 'expired' ELSE a.status::text END,
		       o.depart_earliest
		  FROM asks a JOIN trip_occurrences o ON o.id = a.occurrence_id
		 WHERE a.request_id = $1 AND a.offered_by = 'matcher'
		 ORDER BY a.created_at, a.id`, requestID, now)
	if err != nil {
		return nil, fmt.Errorf("store: listing who was asked: %w", err)
	}
	defer rows.Close()
	var out []Asked
	for rows.Next() {
		var a Asked
		if err := rows.Scan(&a.Status, &a.DepartAt); err != nil {
			return nil, fmt.Errorf("store: listing who was asked: %w", err)
		}
		out = append(out, a)
	}
	return out, rows.Err()
}

// Proposal is a meeting point a driver proposed, as the passenger sees it.
type Proposal struct {
	ID        uuid.UUID `json:"id"`
	AskID     uuid.UUID `json:"ask_id"`
	Label     string    `json:"label"`
	Lon       float64   `json:"lon"`
	Lat       float64   `json:"lat"`
	WalkM     int       `json:"walk_m"`
	ExpiresAt time.Time `json:"expires_at"`
}

// ProposalFor returns the point waiting for the passenger's answer on a
// request, or nil.
func ProposalFor(ctx context.Context, pool *pgxpool.Pool, requestID uuid.UUID, now time.Time) (*Proposal, error) {
	var p Proposal
	err := pool.QueryRow(ctx, `
		SELECT p.id, a.id, p.label, ST_X(p.point), ST_Y(p.point),
		       ST_Distance(rr.origin::geography, p.point::geography)::int, a.expires_at
		  FROM ask_proposals p
		  JOIN asks a ON a.id = p.ask_id
		  JOIN ride_requests rr ON rr.id = a.request_id
		 WHERE a.request_id = $1 AND a.status = 'pending' AND a.expires_at > $2
		 ORDER BY p.created_at DESC LIMIT 1`, requestID, now).
		Scan(&p.ID, &p.AskID, &p.Label, &p.Lon, &p.Lat, &p.WalkM, &p.ExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("store: reading the meeting point: %w", err)
	}
	return &p, nil
}
