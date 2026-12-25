-- +goose Up
-- Identity-only accounts do not have a login phone. Existing OTP accounts are unchanged.
ALTER TABLE users ALTER COLUMN phone DROP NOT NULL;
ALTER TABLE users ADD COLUMN contact_phone text CHECK (contact_phone IS NULL OR char_length(contact_phone) BETWEEN 3 AND 32);
-- +goose Down
ALTER TABLE users DROP COLUMN contact_phone;
-- Keep identity accounts when rolling back. They receive deterministic
-- reserved E.164 placeholders. The application rejects the +999 prefix for
-- OTP, so these values cannot become login credentials or SMS destinations.
WITH numbered AS (
    SELECT id, row_number() OVER (ORDER BY id) AS n
    FROM users WHERE phone IS NULL
)
UPDATE users u
SET phone = '+999' || lpad(numbered.n::text, 12, '0')
FROM numbered
WHERE u.id = numbered.id;
ALTER TABLE users ALTER COLUMN phone SET NOT NULL;
