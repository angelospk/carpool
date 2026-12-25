-- +goose Up
CREATE TABLE guest_reveals (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id uuid NOT NULL REFERENCES guest_requests(id) ON DELETE CASCADE,
    driver_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    revealed_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(request_id, driver_id)
);
-- +goose Down
DROP TABLE guest_reveals;
