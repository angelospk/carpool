// Package mysettings keeps what a person sets about themselves on «Εγώ»: what
// they listen to, how they can be reached and who should know where they are.
package mysettings

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ErrInvalid is something that cannot be kept.
var ErrInvalid = errors.New("mysettings: invalid")

// MaxMusic bounds the list, maxWord each entry of it.
const (
	MaxMusic = 30
	maxWord  = 40
)

// Shared is what one co-rider also listens to.
type Shared struct {
	Name  string   `json:"name"`
	Items []string `json:"items"`
}

// Music is the caller's list, and what they share with whoever they have agreed
// to ride with next.
type Music struct {
	Items  []string `json:"items"`
	Shared []Shared `json:"shared"`
}

func clean(items []string) ([]string, error) {
	out := []string{}
	seen := map[string]bool{}
	for _, item := range items {
		item = strings.Join(strings.Fields(item), " ")
		key := strings.ToLower(item)
		if item == "" || seen[key] {
			continue
		}
		if utf8.RuneCountInString(item) > maxWord {
			return nil, ErrInvalid
		}
		seen[key] = true
		out = append(out, item)
	}
	if len(out) > MaxMusic {
		return nil, ErrInvalid
	}
	return out, nil
}

// SetMusic replaces the list.
func SetMusic(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, items []string) error {
	items, err := clean(items)
	if err != nil {
		return err
	}
	if _, err := pool.Exec(ctx, `UPDATE users SET music = $2, updated_at = now() WHERE id = $1`, userID, items); err != nil {
		return fmt.Errorf("mysettings: saving music: %w", err)
	}
	return nil
}

// GetMusic reads the list. Another person's list is never returned, only what
// it has in common with the caller's, and only once a seat is agreed.
func GetMusic(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID) (Music, error) {
	out := Music{Items: []string{}, Shared: []Shared{}}
	if err := pool.QueryRow(ctx, `SELECT music FROM users WHERE id = $1`, userID).Scan(&out.Items); err != nil {
		return Music{}, fmt.Errorf("mysettings: reading music: %w", err)
	}
	rows, err := pool.Query(ctx, `
		WITH mine AS (SELECT lower(m) AS key FROM users, unnest(music) m WHERE users.id = $1),
		next AS (
			SELECT o.id, t.driver_id
			  FROM trip_occurrences o
			  JOIN route_templates t ON t.id = o.template_id
			 WHERE o.status = 'scheduled' AND o.depart_latest > now()
			   AND EXISTS (SELECT 1 FROM bookings b WHERE b.occurrence_id = o.id AND b.status = 'confirmed'
			                 AND (b.passenger_id = $1 OR t.driver_id = $1))
			 ORDER BY o.depart_earliest LIMIT 1
		),
		others AS (
			SELECT driver_id AS id FROM next WHERE driver_id <> $1
			UNION
			SELECT b.passenger_id FROM next JOIN bookings b ON b.occurrence_id = next.id AND b.status = 'confirmed'
			 WHERE b.passenger_id <> $1
		)
		SELECT u.name, array_agg(m.item ORDER BY m.n)
		  FROM others
		  JOIN users u ON u.id = others.id AND u.status = 'active'
		  CROSS JOIN LATERAL unnest(u.music) WITH ORDINALITY m(item, n)
		 WHERE lower(m.item) IN (SELECT key FROM mine)
		 GROUP BY u.id, u.name ORDER BY u.name, u.id`, userID)
	if err != nil {
		return Music{}, fmt.Errorf("mysettings: shared music: %w", err)
	}
	if out.Shared, err = pgx.CollectRows(rows, pgx.RowToStructByPos[Shared]); err != nil {
		return Music{}, fmt.Errorf("mysettings: shared music: %w", err)
	}
	for i := range out.Shared {
		if f := strings.Fields(out.Shared[i].Name); len(f) > 0 {
			out.Shared[i].Name = f[0]
		}
	}
	return out, nil
}

// The ways of contact. Call, WhatsApp and Viber use the phone number; Messenger
// and Instagram the handle the person typed.
const (
	Call      = "call"
	WhatsApp  = "whatsapp"
	Viber     = "viber"
	Messenger = "messenger"
	Instagram = "instagram"
)

// AllChannels is every way of contact there is.
var AllChannels = []string{Call, WhatsApp, Viber, Messenger, Instagram}

// Channels is what a person turned off, and whether they turned off all of it.
type Channels struct {
	Off    []string `json:"off"`
	Hidden bool     `json:"hidden"`
}

// Has says whether the person lets this way of contact be used.
func (c Channels) Has(channel string) bool { return !c.Hidden && !slices.Contains(c.Off, channel) }

// Both is whether two co-riders can use a channel: each has to allow it.
func Both(a, b Channels, channel string) bool { return a.Has(channel) && b.Has(channel) }

// SetChannels replaces the choice.
func SetChannels(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, c Channels) error {
	for _, off := range c.Off {
		if !slices.Contains(AllChannels, off) {
			return ErrInvalid
		}
	}
	if c.Off == nil {
		c.Off = []string{}
	}
	if _, err := pool.Exec(ctx, `UPDATE users SET channels_off = $2, contact_hidden = $3, updated_at = now() WHERE id = $1`,
		userID, c.Off, c.Hidden); err != nil {
		return fmt.Errorf("mysettings: saving channels: %w", err)
	}
	return nil
}

// ChannelsOf reads the choice of each of these people.
func ChannelsOf(ctx context.Context, pool *pgxpool.Pool, ids []uuid.UUID) (map[uuid.UUID]Channels, error) {
	rows, err := pool.Query(ctx, `SELECT id, channels_off, contact_hidden FROM users WHERE id = ANY($1)`, ids)
	if err != nil {
		return nil, fmt.Errorf("mysettings: reading channels: %w", err)
	}
	defer rows.Close()
	out := map[uuid.UUID]Channels{}
	for rows.Next() {
		var id uuid.UUID
		var c Channels
		if err := rows.Scan(&id, &c.Off, &c.Hidden); err != nil {
			return nil, fmt.Errorf("mysettings: reading channels: %w", err)
		}
		out[id] = c
	}
	return out, rows.Err()
}

// SafetyContact is who should know where the person is.
type SafetyContact struct {
	Name     string `json:"name"`
	Phone    string `json:"phone"`
	OnStart  bool   `json:"on_start"`
	OnArrive bool   `json:"on_arrive"`
	OnLate   bool   `json:"on_late"`
}

// SafetyContactOf returns the contact, or nil when none is set.
func SafetyContactOf(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID) (*SafetyContact, error) {
	var c SafetyContact
	err := pool.QueryRow(ctx, `SELECT name, phone, on_start, on_arrive, on_late FROM safety_contacts WHERE user_id = $1`,
		userID).Scan(&c.Name, &c.Phone, &c.OnStart, &c.OnArrive, &c.OnLate)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("mysettings: reading the contact: %w", err)
	}
	return &c, nil
}

// SetSafetyContact keeps one contact per person; nil forgets it.
func SetSafetyContact(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, c *SafetyContact) error {
	if c == nil {
		if _, err := pool.Exec(ctx, `DELETE FROM safety_contacts WHERE user_id = $1`, userID); err != nil {
			return fmt.Errorf("mysettings: forgetting the contact: %w", err)
		}
		return nil
	}
	name := strings.Join(strings.Fields(c.Name), " ")
	phone := strings.ReplaceAll(c.Phone, " ", "")
	digits := strings.TrimPrefix(phone, "+")
	if name == "" || utf8.RuneCountInString(name) > 60 || len(digits) < 8 || len(digits) > 15 ||
		strings.ContainsFunc(digits, func(r rune) bool { return r < '0' || r > '9' }) {
		return ErrInvalid
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO safety_contacts (user_id, name, phone, on_start, on_arrive, on_late)
		VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (user_id) DO UPDATE SET name = EXCLUDED.name, phone = EXCLUDED.phone,
			on_start = EXCLUDED.on_start, on_arrive = EXCLUDED.on_arrive, on_late = EXCLUDED.on_late`,
		userID, name, phone, c.OnStart, c.OnArrive, c.OnLate); err != nil {
		return fmt.Errorf("mysettings: saving the contact: %w", err)
	}
	return nil
}
