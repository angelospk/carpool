-- +goose Up
-- The name of an agreed meeting point. The proposal is deleted when the seat
-- closes, and the request's origin label names the place that was replaced.
ALTER TABLE bookings ADD COLUMN pickup_label text;

-- +goose Down
ALTER TABLE bookings DROP COLUMN pickup_label;
