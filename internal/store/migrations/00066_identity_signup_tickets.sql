-- +goose Up
CREATE TABLE identity_signup_tickets (
    token_hash text PRIMARY KEY,
    provider text NOT NULL CHECK (provider IN ('google', 'apple')),
    subject text NOT NULL,
    display_name text,
    expires_at timestamptz NOT NULL,
    used_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (provider, subject)
);
-- +goose Down
DROP TABLE identity_signup_tickets;
