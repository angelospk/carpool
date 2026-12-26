// Package privacy keeps who finds whom: the circle settings, the favourites,
// how somebody travels, and the message they send to their own (IDEAS §1).
package privacy

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var (
	// ErrAlliesNeedsAlly: only an ally can ask to travel with allies.
	ErrAlliesNeedsAlly = errors.New("privacy: allies only needs ally")
	// ErrLayer is a layer that is not 1 to 4.
	ErrLayer = errors.New("privacy: no such layer")
	// ErrNotMet: a favourite is somebody you travelled with.
	ErrNotMet = errors.New("privacy: you have not travelled together")
	// ErrPref is a topic or value the app does not know.
	ErrPref = errors.New("privacy: unknown preference")
)

// Settings is a person's circle, both ways, with the filters that go with it.
type Settings struct {
	SeenLayer    int  `json:"seen_layer"`
	FindLayer    int  `json:"find_layer"`
	VerifiedOnly bool `json:"verified_only"`
	Ally         bool `json:"ally"`
	AlliesOnly   bool `json:"allies_only"`
}

// Change is the fields of Settings somebody is setting; nil leaves one as it is.
type Change struct {
	SeenLayer    *int  `json:"seen_layer"`
	FindLayer    *int  `json:"find_layer"`
	VerifiedOnly *bool `json:"verified_only"`
	Ally         *bool `json:"ally"`
	AlliesOnly   *bool `json:"allies_only"`
}

// Get returns the settings, or the defaults for somebody who never chose.
func Get(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID) (Settings, error) {
	s := Settings{SeenLayer: 3, FindLayer: 3}
	err := pool.QueryRow(ctx, `
		SELECT seen_layer, find_layer, verified_only, ally, allies_only
		  FROM user_privacy WHERE user_id = $1`, userID).
		Scan(&s.SeenLayer, &s.FindLayer, &s.VerifiedOnly, &s.Ally, &s.AlliesOnly)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return Settings{}, fmt.Errorf("privacy: reading: %w", err)
	}
	return s, nil
}

// Set applies a change. Turning ally off takes "allies only" with it.
func Set(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, c Change) (Settings, error) {
	for _, l := range []*int{c.SeenLayer, c.FindLayer} {
		if l != nil && (*l < 1 || *l > 4) {
			return Settings{}, ErrLayer
		}
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		return Settings{}, fmt.Errorf("privacy: begin: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	if _, err := tx.Exec(ctx,
		`INSERT INTO user_privacy (user_id) VALUES ($1) ON CONFLICT DO NOTHING`, userID); err != nil {
		return Settings{}, fmt.Errorf("privacy: creating: %w", err)
	}
	var s Settings
	if err := tx.QueryRow(ctx, `
		SELECT seen_layer, find_layer, verified_only, ally, allies_only
		  FROM user_privacy WHERE user_id = $1 FOR UPDATE`, userID).
		Scan(&s.SeenLayer, &s.FindLayer, &s.VerifiedOnly, &s.Ally, &s.AlliesOnly); err != nil {
		return Settings{}, fmt.Errorf("privacy: locking: %w", err)
	}
	set(&s.SeenLayer, c.SeenLayer)
	set(&s.FindLayer, c.FindLayer)
	set(&s.VerifiedOnly, c.VerifiedOnly)
	set(&s.Ally, c.Ally)
	set(&s.AlliesOnly, c.AlliesOnly)
	if !s.Ally {
		if c.AlliesOnly != nil && *c.AlliesOnly {
			return Settings{}, ErrAlliesNeedsAlly
		}
		s.AlliesOnly = false
	}
	if _, err := tx.Exec(ctx, `
		UPDATE user_privacy
		   SET seen_layer = $2, find_layer = $3, verified_only = $4, ally = $5, allies_only = $6,
		       updated_at = now()
		 WHERE user_id = $1`,
		userID, s.SeenLayer, s.FindLayer, s.VerifiedOnly, s.Ally, s.AlliesOnly); err != nil {
		return Settings{}, fmt.Errorf("privacy: saving: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return Settings{}, fmt.Errorf("privacy: commit: %w", err)
	}
	return s, nil
}

func set[T any](into *T, from *T) {
	if from != nil {
		*into = *from
	}
}

// Favorite is one of somebody's own people.
type Favorite struct {
	ID   uuid.UUID `json:"id"`
	Name string    `json:"name"`
}

// Favorites lists them by name.
func Favorites(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID) ([]Favorite, error) {
	rows, err := pool.Query(ctx, `
		SELECT u.id, u.name FROM favorites f
		  JOIN users u ON u.id = f.favorite_id AND u.status = 'active'
		 WHERE f.user_id = $1 ORDER BY u.name, u.id`, userID)
	if err != nil {
		return nil, fmt.Errorf("privacy: favourites: %w", err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowToStructByPos[Favorite])
	if err != nil {
		return nil, fmt.Errorf("privacy: favourites: %w", err)
	}
	return out, nil
}

// AddFavorite keeps somebody, who has to have shared a booked trip with the
// caller: an id alone proves nothing, and a favourite can see more.
func AddFavorite(ctx context.Context, pool *pgxpool.Pool, userID, other uuid.UUID) error {
	tag, err := pool.Exec(ctx, `
		INSERT INTO favorites (user_id, favorite_id)
		SELECT $1::uuid, $2::uuid
		 WHERE $1 <> $2 AND EXISTS (
		       SELECT 1 FROM bookings b
		         JOIN trip_occurrences o ON o.id = b.occurrence_id
		         JOIN route_templates t ON t.id = o.template_id
		        WHERE b.status IN ('confirmed', 'completed')
		          AND ((t.driver_id = $1 AND b.passenger_id = $2)
		            OR (t.driver_id = $2 AND b.passenger_id = $1)
		            OR (b.passenger_id = $1 AND EXISTS (
		                 SELECT 1 FROM bookings x WHERE x.occurrence_id = b.occurrence_id
		                    AND x.passenger_id = $2 AND x.status IN ('confirmed', 'completed')))))
		ON CONFLICT (user_id, favorite_id) DO UPDATE SET favorite_id = excluded.favorite_id`,
		userID, other)
	if err != nil {
		return fmt.Errorf("privacy: keeping: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrNotMet
	}
	return nil
}

// RemoveFavorite lets somebody go. Removing a stranger is not an error.
func RemoveFavorite(ctx context.Context, pool *pgxpool.Pool, userID, other uuid.UUID) error {
	if _, err := pool.Exec(ctx,
		`DELETE FROM favorites WHERE user_id = $1 AND favorite_id = $2`, userID, other); err != nil {
		return fmt.Errorf("privacy: letting go: %w", err)
	}
	return nil
}
