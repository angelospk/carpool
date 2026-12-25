-- +goose Up

-- A guest has no account, so nothing about them can be checked. Only a driver
-- whose route is open to people outside the app (layer 4) and asks for none of
-- women only, verified only or allies only.
-- +goose StatementBegin
CREATE FUNCTION guest_driver(p_driver uuid, p_vis jsonb)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
SELECT u.status = 'active'
   AND listed_openly(p_driver, p_vis, true)
   AND COALESCE((p_vis->>'layer')::int, s.seen_layer, 3) = 4
  FROM users u
  LEFT JOIN user_privacy s ON s.user_id = u.id
 WHERE u.id = p_driver
$$;
-- +goose StatementEnd

-- The same for a departure, where the filters of the riders already in the car
-- count too: they are about the whole car.
-- +goose StatementBegin
CREATE FUNCTION guest_ride(p_occurrence uuid)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
SELECT EXISTS (
    SELECT 1
      FROM trip_occurrences o
      JOIN route_templates t ON t.id = o.template_id
     WHERE o.id = p_occurrence
       AND t.group_id IS NULL
       AND guest_driver(t.driver_id, t.visibility)
       AND NOT EXISTS (
            SELECT 1
              FROM bookings b
              JOIN users u ON u.id = b.passenger_id
              LEFT JOIN ride_requests r ON r.id = b.request_id
              LEFT JOIN user_privacy s ON s.user_id = u.id
             WHERE b.occurrence_id = o.id
               AND b.status = 'confirmed'
               AND (COALESCE((r.visibility->>'women_only')::boolean, u.women_only)
                 OR COALESCE((r.visibility->>'verified_only')::boolean, s.verified_only, false)
                 OR COALESCE((r.visibility->>'allies_only')::boolean, s.allies_only, false))))
$$;
-- +goose StatementEnd

-- And the other way round: once a guest holds a seat, somebody who keeps to
-- women, verified people or allies is not put in that car.
ALTER FUNCTION ride_allowed(uuid, uuid, uuid, jsonb, uuid) RENAME TO ride_allowed_members;
-- +goose StatementBegin
CREATE FUNCTION ride_allowed(
    p_driver uuid,
    p_passenger uuid,
    p_occurrence uuid,
    p_vis jsonb,
    p_template uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
SELECT ride_allowed_members(p_driver, p_passenger, p_occurrence, p_vis, p_template)
   AND NOT EXISTS (
        SELECT 1
          FROM guest_requests g
          JOIN users u ON u.id = p_passenger
          LEFT JOIN user_privacy s ON s.user_id = u.id
         WHERE g.booked_id = p_occurrence
           AND g.status = 'accepted'
           AND (COALESCE((p_vis->>'women_only')::boolean, u.women_only)
             OR COALESCE((p_vis->>'verified_only')::boolean, s.verified_only, false)
             OR COALESCE((p_vis->>'allies_only')::boolean, s.allies_only, false)))
$$;
-- +goose StatementEnd

-- +goose Down
DROP FUNCTION ride_allowed(uuid, uuid, uuid, jsonb, uuid);
ALTER FUNCTION ride_allowed_members(uuid, uuid, uuid, jsonb, uuid) RENAME TO ride_allowed;
DROP FUNCTION guest_ride(uuid);
DROP FUNCTION guest_driver(uuid, jsonb);
