-- +goose Up

-- A place with a QR on it (IDEAS §11.1). Made by the operator, never over HTTP.
CREATE TABLE guest_stops (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slug       text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9-]{2,60}$'),
    label      text NOT NULL CHECK (char_length(label) BETWEEN 1 AND 80),
    latitude   double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude  double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
    created_at timestamptz NOT NULL DEFAULT now()
);

-- +goose Down
DROP TABLE guest_stops;
