-- Five checks on the booking tables. Zero rows means the data is consistent;
-- any row is a violation, listed below, and psql exits non-zero.
--
--   psql "$DSN" -v ON_ERROR_STOP=1 -f scripts/check-booking-invariants.sql
--
-- A plain SELECT of violations exits 0 whether it finds any or not, so the
-- verdict is a RAISE EXCEPTION at the end. ON_ERROR_STOP is set here as well,
-- so a caller that forgets the flag still gets the failing exit code.
\set ON_ERROR_STOP on

CREATE TEMP VIEW booking_violations AS
WITH occupied AS (
    SELECT occurrence_id, SUM(seats) AS seats
    FROM (
        SELECT occurrence_id, seats FROM bookings WHERE status IN ('confirmed', 'completed')
        UNION ALL
        SELECT booked_id, seats FROM guest_requests WHERE status = 'accepted'
    ) held
    GROUP BY occurrence_id
)
SELECT 'overbooked' AS problem, o.id
FROM trip_occurrences o
JOIN occupied b ON b.occurrence_id = o.id
WHERE b.seats > o.seats_total

UNION ALL

SELECT 'duplicate_booking', request_id
FROM bookings
WHERE request_id IS NOT NULL
  AND status IN ('confirmed', 'completed')
GROUP BY request_id
HAVING COUNT(*) > 1

UNION ALL

SELECT 'pending_on_cancelled_trip', a.id
FROM asks a
JOIN trip_occurrences o ON o.id = a.occurrence_id
WHERE a.status = 'pending'
  AND o.status = 'cancelled'

UNION ALL

SELECT 'invalid_confirmed_trip', b.id
FROM bookings b
LEFT JOIN trip_occurrences o ON o.id = b.occurrence_id
WHERE b.status = 'confirmed'
  AND (o.id IS NULL OR o.status = 'cancelled')

UNION ALL

SELECT 'seat_counter_mismatch', o.id
FROM trip_occurrences o
LEFT JOIN occupied b ON b.occurrence_id = o.id
WHERE o.status <> 'cancelled'
  AND o.seats_free + COALESCE(b.seats, 0) <> o.seats_total;

SELECT problem, id FROM booking_violations ORDER BY problem, id;

DO $$
DECLARE
    found integer;
BEGIN
    SELECT count(*) INTO found FROM booking_violations;
    IF found > 0 THEN
        RAISE EXCEPTION 'booking invariants violated: % row(s), listed above', found;
    END IF;
END
$$;
