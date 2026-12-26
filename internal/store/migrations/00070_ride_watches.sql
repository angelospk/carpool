-- +goose Up
-- Radar (IDEAS §4, §5): what somebody looks for, told when a ride they may
-- join appears. A NULL destination is «Έκπληξέ με»: anywhere.
CREATE TABLE ride_watches (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id           uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    origin            geometry(Point, 4326) NOT NULL,
    origin_label      text NOT NULL,
    destination       geometry(Point, 4326),
    destination_label text,
    -- 0 is Sunday; empty is any day. Minutes after local midnight.
    days              smallint[] NOT NULL DEFAULT '{}',
    after_min         int CHECK (after_min BETWEEN 0 AND 1439),
    before_min        int CHECK (before_min BETWEEN 0 AND 1439),
    max_road_min      int CHECK (max_road_min > 0),
    active            boolean NOT NULL DEFAULT true,
    created_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ride_watches_user ON ride_watches (user_id);

-- What a watch was told about or turned down.
CREATE TABLE watch_hits (
    watch_id      uuid NOT NULL REFERENCES ride_watches(id) ON DELETE CASCADE,
    occurrence_id uuid NOT NULL REFERENCES trip_occurrences(id) ON DELETE CASCADE,
    template_id   uuid NOT NULL,
    notified_at   timestamptz,
    dismissed_at  timestamptz,
    PRIMARY KEY (watch_id, occurrence_id)
);

-- +goose Down
DROP TABLE watch_hits;
DROP TABLE ride_watches;
