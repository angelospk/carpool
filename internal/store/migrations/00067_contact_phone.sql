-- +goose Up
-- Identity-only accounts do not have a login phone. Existing OTP accounts are unchanged.
ALTER TABLE users ALTER COLUMN phone DROP NOT NULL;
ALTER TABLE users ADD COLUMN contact_phone text CHECK (contact_phone IS NULL OR char_length(contact_phone) BETWEEN 3 AND 32);
-- +goose Down
ALTER TABLE users DROP COLUMN contact_phone;
-- Identity accounts cannot exist in the pre-identity schema. Remove only those
-- rows before restoring the old NOT NULL invariant.
DELETE FROM user_identities WHERE user_id IN (SELECT id FROM users WHERE phone IS NULL);
DELETE FROM users WHERE phone IS NULL;
ALTER TABLE users ALTER COLUMN phone SET NOT NULL;
