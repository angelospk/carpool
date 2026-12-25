-- +goose Up
CREATE UNIQUE INDEX guest_one_open_phone ON guest_requests(phone_hash) WHERE status IN ('open','contacted');
CREATE UNIQUE INDEX guest_one_open_device ON guest_requests(device_hash) WHERE status IN ('open','contacted');
ALTER TABLE guest_requests ADD COLUMN wrong_code_attempts smallint NOT NULL DEFAULT 0;
ALTER TABLE guest_requests ADD COLUMN occurrence_id uuid REFERENCES trip_occurrences(id) ON DELETE SET NULL;
-- +goose Down
ALTER TABLE guest_requests DROP COLUMN wrong_code_attempts;
ALTER TABLE guest_requests DROP COLUMN occurrence_id;
DROP INDEX guest_one_open_device;
DROP INDEX guest_one_open_phone;
