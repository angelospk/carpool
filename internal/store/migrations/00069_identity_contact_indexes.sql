-- +goose Up
CREATE INDEX user_identities_user_id_idx ON user_identities(user_id);
CREATE INDEX contact_agreements_requester_idx ON contact_agreements(requester_id, status);
CREATE INDEX identity_signup_tickets_expiry_idx ON identity_signup_tickets(expires_at) WHERE used_at IS NULL;
-- +goose Down
DROP INDEX identity_signup_tickets_expiry_idx;
DROP INDEX contact_agreements_requester_idx;
DROP INDEX user_identities_user_id_idx;
