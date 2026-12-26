-- name: lock_passenger
SELECT pg_advisory_xact_lock(hashtextextended('ask:' || $1::text, 0));
-- name: lock_trip
SELECT o.seats_free, t.driver_id::text FROM trip_occurrences o
JOIN route_templates t ON t.id = o.template_id WHERE o.id = $1 FOR UPDATE OF o;
-- name: allowed
SELECT ride_allowed($1, $2, $3) AND NOT EXISTS (
  SELECT 1 FROM bookings WHERE occurrence_id = $3 AND passenger_id = $2);
-- name: book
WITH r AS (
  INSERT INTO ride_requests (passenger_id, origin, destination, window_start, window_end, seats, kind, status)
  VALUES ($1, 'SRID=4326;POINT(26 41)', 'SRID=4326;POINT(26.1 41.1)', now(), now() + interval '1 hour', $3, 'open', 'matched')
  RETURNING id), a AS (
  INSERT INTO asks (request_id, occurrence_id, detour_min, detour_km, pickup_point, dropoff_point, suggested_price_eur, itinerary_version, status, expires_at)
  SELECT r.id, $2, 0, 0, 'SRID=4326;POINT(26 41)', 'SRID=4326;POINT(26.1 41.1)', 0, 0, 'accepted', now() + interval '1 hour' FROM r
  RETURNING id, request_id)
INSERT INTO bookings (occurrence_id, request_id, passenger_id, ask_id, seats, price_eur, pickup_point, dropoff_point)
SELECT $2, a.request_id, $1, a.id, $3, 0, 'SRID=4326;POINT(26 41)', 'SRID=4326;POINT(26.1 41.1)' FROM a;
-- name: take
UPDATE trip_occurrences SET seats_free = seats_free - $2, itinerary_version = itinerary_version + 1 WHERE id = $1;
-- name: outbox
INSERT INTO outbox (kind, payload, idempotency_key, run_after)
VALUES ('accepted', jsonb_build_object('trip', $1::text), 'accept:' || $1::text || ':' || $2::text, now());
