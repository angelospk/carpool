-- +goose Up

-- Slice 5, «the trip». The trust marks are older: see 00054.

-- What a passenger said about the plate at the kerb. The first answer stands,
-- once per seat and plate. The plate is kept so that a new one starts from zero.
CREATE TABLE plate_confirmations (
    booking_id   uuid NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
    vehicle_id   uuid NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
    passenger_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    plate        text NOT NULL,
    matches      boolean NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (booking_id, plate)
);
CREATE INDEX plate_confirmations_vehicle ON plate_confirmations (vehicle_id, plate) WHERE matches;

-- «Θέλω να κατέβω», once per seat. The stop is stored so that asking again
-- answers the same.
CREATE TABLE stop_requests (
    booking_id uuid PRIMARY KEY REFERENCES bookings(id) ON DELETE CASCADE,
    label      text,
    lat        double precision,
    lon        double precision,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- «Έρχομαι εγώ σε σένα»: how far the passenger would otherwise have walked.
ALTER TABLE bookings ADD COLUMN come_to_you_m integer CHECK (come_to_you_m >= 0);

-- Null is «nobody said».
ALTER TABLE vehicles ADD COLUMN ac boolean;

-- What the registry answered for a plate. No VIN and no mileage.
CREATE TABLE plate_lookups (
    plate      text PRIMARY KEY,
    car        jsonb NOT NULL,
    fetched_at timestamptz NOT NULL
);

-- One photo per meeting point; the first stands until a moderator removes it.
CREATE TABLE meeting_point_photos (
    point_id     text PRIMARY KEY,
    by_user      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    data         bytea NOT NULL,
    content_type text NOT NULL,
    sha256       bytea NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT now()
);

-- +goose Down
DROP TABLE meeting_point_photos;
DROP TABLE plate_lookups;
ALTER TABLE vehicles DROP COLUMN ac;
ALTER TABLE bookings DROP COLUMN come_to_you_m;
DROP TABLE stop_requests;
DROP TABLE plate_confirmations;
