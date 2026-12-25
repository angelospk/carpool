-- +goose Up
CREATE TABLE guest_stops (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slug text NOT NULL UNIQUE CHECK (slug ~ '^[A-Za-z0-9_-]{2,80}$'),
    label text NOT NULL CHECK (char_length(label) BETWEEN 1 AND 160),
    latitude double precision,
    longitude double precision,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);
-- +goose Down
DROP TABLE guest_stops;
