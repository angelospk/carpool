-- +goose Up
CREATE INDEX identity_signup_tickets_expiry_idx ON identity_signup_tickets(expires_at);
-- +goose Down
DROP INDEX identity_signup_tickets_expiry_idx;
