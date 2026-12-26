package plates

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// cacheFor is how long a stored answer is served. Short enough that insurance
// which lapsed is not shown as valid for long.
const cacheFor = 24 * time.Hour

// Cached answers from plate_lookups, and asks next when it has nothing fresh.
// Only answers about a car are stored.
func Cached(ctx context.Context, pool *pgxpool.Pool, now time.Time, next Lookup, plate string) (Car, error) {
	var raw []byte
	var car Car
	err := pool.QueryRow(ctx, `SELECT car FROM plate_lookups WHERE plate = $1 AND fetched_at > $2`,
		plate, now.Add(-cacheFor)).Scan(&raw)
	switch {
	case err == nil:
		if err := json.Unmarshal(raw, &car); err != nil {
			return Car{}, fmt.Errorf("plates: reading a stored answer: %w", err)
		}
		return car, nil
	case !errors.Is(err, pgx.ErrNoRows):
		return Car{}, fmt.Errorf("plates: reading the cache: %w", err)
	}

	car, err = next.Lookup(ctx, plate)
	if err != nil {
		return Car{}, err
	}
	raw, err = json.Marshal(car)
	if err != nil {
		return Car{}, fmt.Errorf("plates: storing an answer: %w", err)
	}
	// Old answers go as new ones arrive: a plate is not kept for longer than it
	// is of use.
	if _, err := pool.Exec(ctx, `DELETE FROM plate_lookups WHERE fetched_at <= $1`, now.Add(-cacheFor)); err != nil {
		return Car{}, fmt.Errorf("plates: clearing the cache: %w", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO plate_lookups (plate, car, fetched_at) VALUES ($1, $2, $3)
		ON CONFLICT (plate) DO UPDATE SET car = EXCLUDED.car, fetched_at = EXCLUDED.fetched_at`,
		plate, raw, now); err != nil {
		return Car{}, fmt.Errorf("plates: storing an answer: %w", err)
	}
	return car, nil
}
