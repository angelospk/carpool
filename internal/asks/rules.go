package asks

import (
	"context"
	"log/slog"
	"time"

	"github.com/google/uuid"

	"carpool/internal/notices"
	"carpool/internal/outbox"
	"carpool/internal/rules"
)

// ruleGrace is how long the question of a driver with rules is held back.
const ruleGrace = 5 * time.Second

// answerByRules says what the driver said in advance about an ask that has just
// been written. Anything that goes wrong leaves the question with the driver,
// which is where it would be with no rules at all.
func (s *Service) answerByRules(ctx context.Context, askID, driverID uuid.UUID) {
	if err := s.applyRules(ctx, askID, driverID); err != nil {
		slog.Warn("rules.not_applied", "ask_id", askID, "error", err)
	}
}

func (s *Service) applyRules(ctx context.Context, askID, driverID uuid.UUID) error {
	all, err := rules.Load(ctx, s.pool, driverID)
	if err != nil || len(all) == 0 {
		return err
	}
	facts, err := rules.ScanFacts(s.pool.QueryRow(ctx, rules.FactsSQL+` AND a.id = $2`, driverID, askID), nil)
	if err != nil {
		return err
	}
	answer := rules.Decide(all, facts)
	if answer != rules.Yes && answer != rules.No {
		return nil
	}
	// Written before the answer, so that the push asking the question finds it
	// and is dropped; taken back if the answer is refused.
	if _, err := s.pool.Exec(ctx, `INSERT INTO ask_rule_answers (ask_id, action, answered_at) VALUES ($1, $2, $3)`,
		askID, answer, s.clock.Now()); err != nil {
		return err
	}
	if answer == rules.No {
		err = s.Decline(ctx, askID, driverID)
	} else {
		_, err = s.Accept(ctx, askID, driverID)
	}
	if err != nil {
		if _, undo := s.pool.Exec(ctx, `DELETE FROM ask_rule_answers WHERE ask_id = $1`, askID); undo != nil {
			return undo
		}
		return err
	}
	if answer == rules.No {
		return nil
	}
	msg, err := notices.RuleSaidYes(driverID, askID)
	if err != nil {
		return err
	}
	return outbox.Enqueue(ctx, s.pool, msg, s.clock.Now())
}
