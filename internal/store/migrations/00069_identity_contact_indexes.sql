-- +goose Up
DROP TABLE IF EXISTS contact_agreements;
CREATE INDEX user_identities_user_id_idx ON user_identities(user_id);
CREATE INDEX identity_signup_tickets_expiry_idx ON identity_signup_tickets(expires_at) WHERE used_at IS NULL;
-- +goose Down
DROP INDEX identity_signup_tickets_expiry_idx;
DROP INDEX user_identities_user_id_idx;
