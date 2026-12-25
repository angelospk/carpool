-- +goose Up
CREATE TABLE guest_requests (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    token_hash bytea NOT NULL UNIQUE,
    stop_id uuid NOT NULL REFERENCES guest_stops(id) ON DELETE CASCADE,
    phone text NOT NULL CHECK (phone ~ E'^\\+[1-9][0-9]{7,14}$'),
    phone_hash bytea NOT NULL,
    device_hash bytea NOT NULL,
    ip inet NOT NULL,
    destination text NOT NULL CHECK (char_length(destination) BETWEEN 1 AND 160),
    guest_name text NOT NULL CHECK (char_length(guest_name) BETWEEN 1 AND 80),
    wait_until timestamptz,
    seats smallint NOT NULL DEFAULT 1 CHECK (seats BETWEEN 1 AND 4),
    amount_eur numeric(6,2) CHECK (amount_eur >= 0),
    code_hash bytea NOT NULL,
    status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','contacted','accepted','declined','cancelled','expired')),
    driver_id uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL DEFAULT (now() + interval '12 hours'),
    contacted_at timestamptz,
    accepted_at timestamptz
);
CREATE INDEX guest_requests_stop_status ON guest_requests(stop_id, status, created_at DESC);
CREATE INDEX guest_requests_phone_day ON guest_requests(phone_hash, created_at);
CREATE INDEX guest_requests_device_day ON guest_requests(device_hash, created_at);
CREATE INDEX guest_requests_ip_day ON guest_requests(ip, created_at);
-- +goose Down
DROP TABLE guest_requests;
