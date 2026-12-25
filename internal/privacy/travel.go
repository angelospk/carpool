package privacy

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// TravelPref is one answer of "Ταξιδεύω έτσι". Value is the position of the
// chosen answer; Must hides anybody who answered otherwise.
type TravelPref struct {
	Topic string `json:"topic"`
	Value int    `json:"value"`
	Must  bool   `json:"must"`
}

// legacyTags is what each answer says in the older vocabulary, which the
// profile of another person and the pet rule still read. "" says nothing.
var legacyTags = map[string][3]string{
	"smoking": {"no_smoking", "", "smoking_ok"},
	"pets":    {"no_pets", "pets_ok", "pets_ok"},
	"talk":    {"quiet_ride", "", "chatty"},
	"music":   {"", "music_on", "music_on"},
	"ac":      {"", "", "air_conditioning"},
}

// Travel returns the answers somebody gave, in topic order.
func Travel(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID) ([]TravelPref, error) {
	rows, err := pool.Query(ctx,
		`SELECT topic, value, must FROM travel_prefs WHERE user_id = $1 ORDER BY topic`, userID)
	if err != nil {
		return nil, fmt.Errorf("privacy: travel: %w", err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowToStructByPos[TravelPref])
	if err != nil {
		return nil, fmt.Errorf("privacy: travel: %w", err)
	}
	return out, nil
}

// SetTravel replaces the answers, and the tags that say the same thing.
func SetTravel(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, prefs []TravelPref) error {
	seen := map[string]bool{}
	for _, p := range prefs {
		if _, ok := legacyTags[p.Topic]; !ok || p.Value < 0 || p.Value > 2 || seen[p.Topic] {
			return ErrPref
		}
		seen[p.Topic] = true
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("privacy: begin: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	if _, err := tx.Exec(ctx, `DELETE FROM travel_prefs WHERE user_id = $1`, userID); err != nil {
		return fmt.Errorf("privacy: clearing travel: %w", err)
	}
	for _, p := range prefs {
		if _, err := tx.Exec(ctx,
			`INSERT INTO travel_prefs (user_id, topic, value, must) VALUES ($1, $2, $3, $4)`,
			userID, p.Topic, p.Value, p.Must); err != nil {
			return fmt.Errorf("privacy: saving travel: %w", err)
		}
		var every []string
		for _, tag := range legacyTags[p.Topic] {
			if tag != "" {
				every = append(every, tag)
			}
		}
		if _, err := tx.Exec(ctx,
			`DELETE FROM user_preferences WHERE user_id = $1 AND tag = ANY($2)`, userID, every); err != nil {
			return fmt.Errorf("privacy: clearing tags: %w", err)
		}
		// The keep_to_myself tag says the same thing as quiet_ride.
		if p.Topic == "talk" {
			if _, err := tx.Exec(ctx,
				`DELETE FROM user_preferences WHERE user_id = $1 AND tag = 'keep_to_myself'`, userID); err != nil {
				return fmt.Errorf("privacy: clearing tags: %w", err)
			}
		}
		if tag := legacyTags[p.Topic][p.Value]; tag != "" {
			if _, err := tx.Exec(ctx,
				`INSERT INTO user_preferences (user_id, tag) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
				userID, tag); err != nil {
				return fmt.Errorf("privacy: saving a tag: %w", err)
			}
		}
	}
	return tx.Commit(ctx)
}
