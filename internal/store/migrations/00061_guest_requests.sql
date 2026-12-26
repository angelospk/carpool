-- +goose Up

-- Somebody without an account asking for a seat. The personal columns are
-- nullable because the janitor empties them the next day on a seat that was
-- taken: the row stays, so that the seats of the departure still add up.
CREATE TABLE guest_requests (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    token_hash  bytea NOT NULL UNIQUE,
    -- Of the token hash and the four digits, so a dump does not list codes.
    code_hash   bytea NOT NULL,
    stop_id     uuid NOT NULL REFERENCES guest_stops(id) ON DELETE CASCADE,
    phone       text CHECK (phone ~ '^\+[1-9][0-9]{7,14}$'),
    phone_hash  bytea,
    device_hash bytea,
    ip          inet,
    guest_name  text CHECK (char_length(guest_name) BETWEEN 1 AND 40),
    destination text CHECK (char_length(destination) BETWEEN 1 AND 80),
    seats       smallint NOT NULL CHECK (seats BETWEEN 1 AND 4),
    -- The departure the guest named; NULL asks whoever passes.
    ride_id     uuid REFERENCES trip_occurrences(id) ON DELETE CASCADE,
    -- The departure a driver gave the seats on.
    booked_id   uuid REFERENCES trip_occurrences(id) ON DELETE CASCADE,
    status      text NOT NULL DEFAULT 'open'
                CHECK (status IN ('open','contacted','accepted','declined','cancelled','expired')),
    -- The only driver who has the phone.
    driver_id   uuid REFERENCES users(id) ON DELETE SET NULL,
    declined_by uuid[] NOT NULL DEFAULT '{}',
    wrong_codes smallint NOT NULL DEFAULT 0,
    created_at  timestamptz NOT NULL,
    expires_at  timestamptz NOT NULL
);
CREATE INDEX guest_requests_open ON guest_requests (status, expires_at);
CREATE INDEX guest_requests_stop_day ON guest_requests (stop_id, created_at);
CREATE INDEX guest_requests_ip_day ON guest_requests (ip, created_at);
CREATE INDEX guest_requests_phone_day ON guest_requests (phone_hash, created_at);
CREATE INDEX guest_requests_device_day ON guest_requests (device_hash, created_at);
CREATE UNIQUE INDEX guest_one_open_phone ON guest_requests (phone_hash)
    WHERE status IN ('open','contacted');
CREATE UNIQUE INDEX guest_one_open_device ON guest_requests (device_hash)
    WHERE status IN ('open','contacted');

-- +goose Down
DROP TABLE guest_requests;
