-- +goose Up
CREATE INDEX IF NOT EXISTS route_templates_driver_all ON route_templates (driver_id);
CREATE INDEX IF NOT EXISTS bookings_request_created ON bookings (request_id, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS bookings_passenger_live_occ ON bookings (passenger_id, occurrence_id)
    WHERE status IN ('confirmed', 'completed');

-- +goose Down
DROP INDEX IF EXISTS bookings_passenger_live_occ;
DROP INDEX IF EXISTS bookings_request_created;
DROP INDEX IF EXISTS route_templates_driver_all;
