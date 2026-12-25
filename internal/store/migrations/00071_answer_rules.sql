-- +goose Up
-- A driver's answers given in advance (IDEAS §10). When two match an ask, the
-- most careful one wins.
CREATE TABLE answer_rules (
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    position   smallint NOT NULL,
    kind       text NOT NULL,
    action     text NOT NULL CHECK (action IN ('yes', 'no', 'ask')),
    who        text CHECK (who IN ('group', 'favorite', 'anyone')),
    minutes    int CHECK (minutes BETWEEN 1 AND 120),
    after_min  int CHECK (after_min BETWEEN 0 AND 1439),
    enabled    boolean NOT NULL DEFAULT true,
    PRIMARY KEY (user_id, position)
);

-- The asks a rule answered, so the driver can be told what was said for them.
CREATE TABLE ask_rule_answers (
    ask_id      uuid PRIMARY KEY REFERENCES asks(id) ON DELETE CASCADE,
    action      text NOT NULL CHECK (action IN ('yes', 'no')),
    answered_at timestamptz NOT NULL
);

-- +goose Down
DROP TABLE ask_rule_answers;
DROP TABLE answer_rules;
