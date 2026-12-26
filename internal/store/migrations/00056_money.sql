-- +goose Up
-- The bill is worked out on arrival (specs/IDEAS.md §6). bookings.price_eur
-- stays and becomes the ceiling ("up to X €"); final_price_eur is what each
-- seat pays once they are there, never more than that ceiling.
ALTER TABLE bookings
    ADD COLUMN final_price_eur numeric(8, 2) CHECK (final_price_eur >= 0),
    ADD COLUMN final_breakdown jsonb;

-- A driver's own figure, at or below the suggested one.
ALTER TABLE route_templates ADD COLUMN own_price_eur numeric(6, 2) CHECK (own_price_eur > 0);
ALTER TABLE trip_occurrences ADD COLUMN own_price_eur numeric(6, 2) CHECK (own_price_eur > 0);

-- What a passenger will give: NULL anything, 0 only free cars, else up to it.
ALTER TABLE ride_requests ADD COLUMN budget_eur numeric(6, 2) CHECK (budget_eur >= 0);

-- How a driver is paid, shown to their own passengers only.
ALTER TABLE users
    ADD COLUMN revolut_tag text CHECK (char_length(revolut_tag) <= 40),
    ADD COLUMN iris_phone  text CHECK (char_length(iris_phone) <= 20);

ALTER TABLE ratings ADD COLUMN tags text[] NOT NULL DEFAULT '{}';

-- Ratings open together: after seven days, or once both sides have written,
-- never on the day they were written (specs/IDEAS.md §8).
-- +goose StatementBegin
CREATE VIEW visible_ratings AS
SELECT r.* FROM ratings r
 WHERE r.created_at <= now() - interval '7 days'
    OR EXISTS (SELECT 1 FROM ratings o
                WHERE o.booking_id = r.booking_id AND o.rater_id = r.ratee_id
                  AND (greatest(r.created_at, o.created_at) AT TIME ZONE 'Europe/Athens')::date
                      < (now() AT TIME ZONE 'Europe/Athens')::date);
-- +goose StatementEnd

-- +goose Down
DROP VIEW visible_ratings;
ALTER TABLE ratings DROP COLUMN tags;
ALTER TABLE users DROP COLUMN revolut_tag, DROP COLUMN iris_phone;
ALTER TABLE ride_requests DROP COLUMN budget_eur;
ALTER TABLE trip_occurrences DROP COLUMN own_price_eur;
ALTER TABLE route_templates DROP COLUMN own_price_eur;
ALTER TABLE bookings DROP COLUMN final_price_eur, DROP COLUMN final_breakdown;
