// Package rules answers an ask the way its driver said to in advance
// (specs/IDEAS.md §10).
package rules

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Action is what a rule says. Ask is the careful middle: it stops a yes and
// leaves the question with the driver.
type Action string

// The three answers, the most careful first.
const (
	No  Action = "no"
	Ask Action = "ask"
	Yes Action = "yes"
)

// The kinds of rule. Who is the only one that can say yes.
const (
	Who        = "who"         // {yes} if it is {who} and the detour is at most {minutes}
	NoRoom     = "no_room"     // {no} if the things do not fit
	NoReviews  = "no_reviews"  // {ask} if they have no reviews
	LongDetour = "long_detour" // {no} if the detour is over {minutes}
	Pets       = "pets"        // {ask} if there is an animal
	Late       = "late"        // {no} for a departure from {after_min}
	BigLuggage = "big_luggage" // {no} if there are big things
)

// Rule is one answer given in advance.
type Rule struct {
	Kind     string  `json:"kind"`
	Action   Action  `json:"action"`
	Who      *string `json:"who,omitempty"`
	Minutes  *int    `json:"minutes,omitempty"`
	AfterMin *int    `json:"after_min,omitempty"`
	Enabled  bool    `json:"enabled"`
}

// Facts is what a rule looks at in one ask.
type Facts struct {
	DetourMin float64
	Coworker  bool // shares a group with the driver
	Favorite  bool
	Reviews   int
	Fits      bool
	Pet       bool
	Big       bool
	DepartMin int // minutes after local midnight
}

// MaxRules bounds what one person keeps.
const MaxRules = 12

// ErrInvalid is a rule that cannot be kept.
var ErrInvalid = errors.New("rules: invalid rule")

// Validate checks that a rule says something the matcher can read.
func (r Rule) Validate() error {
	minutes := r.Minutes != nil && *r.Minutes >= 1 && *r.Minutes <= 120
	ok := false
	switch r.Kind {
	case Who:
		ok = r.Who != nil && slices.Contains([]string{"group", "favorite", "anyone"}, *r.Who) && minutes
	case LongDetour:
		ok = minutes && r.Action != Yes
	case Late:
		ok = r.AfterMin != nil && *r.AfterMin >= 0 && *r.AfterMin < 24*60 && r.Action != Yes
	case NoRoom, NoReviews, Pets, BigLuggage:
		ok = r.Action != Yes
	}
	if !ok || (r.Action != Yes && r.Action != No && r.Action != Ask) {
		return ErrInvalid
	}
	return nil
}

func (r Rule) matches(f Facts) bool {
	if !r.Enabled || r.Validate() != nil {
		return false
	}
	switch r.Kind {
	case Who:
		who := *r.Who == "anyone" || (*r.Who == "group" && f.Coworker) || (*r.Who == "favorite" && f.Favorite)
		return who && f.DetourMin <= float64(*r.Minutes)
	case NoRoom:
		return !f.Fits
	case NoReviews:
		return f.Reviews == 0
	case LongDetour:
		return f.DetourMin > float64(*r.Minutes)
	case Pets:
		return f.Pet
	case Late:
		return f.DepartMin >= *r.AfterMin
	case BigLuggage:
		return f.Big
	}
	return false
}

// Decide is the answer the rules give, or "" when none of them speaks. When two
// do, the more careful one wins: no, then ask, then yes.
func Decide(all []Rule, f Facts) Action {
	var out Action
	rank := map[Action]int{Yes: 1, Ask: 2, No: 3}
	for _, r := range all {
		if r.matches(f) && rank[r.Action] > rank[out] {
			out = r.Action
		}
	}
	return out
}

type queryer interface {
	Query(context.Context, string, ...any) (pgx.Rows, error)
}

// Load returns a person's rules in the order they keep them.
func Load(ctx context.Context, db queryer, userID uuid.UUID) ([]Rule, error) {
	rows, err := db.Query(ctx, `
		SELECT kind, action, who, minutes, after_min, enabled
		  FROM answer_rules WHERE user_id = $1 ORDER BY position`, userID)
	if err != nil {
		return nil, fmt.Errorf("rules: loading: %w", err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowToStructByPos[Rule])
	if err != nil {
		return nil, fmt.Errorf("rules: loading: %w", err)
	}
	return out, nil
}

// Save replaces a person's rules.
func Save(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, all []Rule) error {
	if len(all) > MaxRules {
		return ErrInvalid
	}
	for _, r := range all {
		if err := r.Validate(); err != nil {
			return err
		}
	}
	return pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `DELETE FROM answer_rules WHERE user_id = $1`, userID); err != nil {
			return fmt.Errorf("rules: clearing: %w", err)
		}
		for i, r := range all {
			if _, err := tx.Exec(ctx, `
				INSERT INTO answer_rules (user_id, position, kind, action, who, minutes, after_min, enabled)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
				userID, i, r.Kind, r.Action, r.Who, r.Minutes, r.AfterMin, r.Enabled); err != nil {
				return fmt.Errorf("rules: saving: %w", err)
			}
		}
		return nil
	})
}

// FactsSQL reads the Facts of asks a, with $1 the driver. Its columns are in
// the order ScanFacts takes them.
const FactsSQL = `
	SELECT a.detour_min::float8,
	       EXISTS (SELECT 1 FROM group_members x JOIN group_members y
	                 ON y.group_id = x.group_id AND y.left_at IS NULL
	                WHERE x.user_id = $1 AND x.left_at IS NULL AND y.user_id = rr.passenger_id),
	       EXISTS (SELECT 1 FROM favorites f WHERE f.user_id = $1 AND f.favorite_id = rr.passenger_id),
	       (SELECT count(*)::int FROM visible_ratings v WHERE v.ratee_id = rr.passenger_id),
	       luggage_fits(a.occurrence_id, rr.luggage, rr.luggage_count),
	       rr.pet IS NOT NULL,
	       rr.luggage_count > 0 AND rr.luggage IN ('suitcase', 'bulky'),
	       o.depart_earliest
	  FROM asks a
	  JOIN ride_requests rr ON rr.id = a.request_id
	  JOIN trip_occurrences o ON o.id = a.occurrence_id
	  JOIN route_templates t ON t.id = o.template_id
	 WHERE t.driver_id = $1`

// ScanFacts reads one row of FactsSQL.
func ScanFacts(row pgx.Row, loc *time.Location) (Facts, error) {
	var f Facts
	var departs time.Time
	if err := row.Scan(&f.DetourMin, &f.Coworker, &f.Favorite, &f.Reviews, &f.Fits, &f.Pet, &f.Big, &departs); err != nil {
		return Facts{}, fmt.Errorf("rules: reading the ask: %w", err)
	}
	if loc == nil {
		var err error
		if loc, err = time.LoadLocation("Europe/Athens"); err != nil {
			loc = time.UTC
		}
	}
	local := departs.In(loc)
	f.DepartMin = local.Hour()*60 + local.Minute()
	return f, nil
}

// Preview says how many of the last week's asks these rules would have said
// yes and no to.
func Preview(ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, all []Rule, now time.Time, loc *time.Location) (yes, no int, err error) {
	rows, err := pool.Query(ctx, FactsSQL+` AND a.offered_by = 'matcher' AND a.created_at > $2`,
		userID, now.AddDate(0, 0, -7))
	if err != nil {
		return 0, 0, fmt.Errorf("rules: last week: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		f, err := ScanFacts(rows, loc)
		if err != nil {
			return 0, 0, err
		}
		switch Decide(all, f) {
		case Yes:
			yes++
		case No:
			no++
		}
	}
	return yes, no, rows.Err()
}
