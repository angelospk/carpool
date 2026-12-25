-- +goose Up

-- A NULL trip has the legacy uniform-capacity meaning.  A non-NULL trip has
-- one slot count for each item size.  Keeping the columns nullable lets old
-- clients and old rows retain exactly the old behaviour.
ALTER TABLE route_templates
    ADD COLUMN luggage_suitcases smallint,
    ADD COLUMN luggage_cabins    smallint,
    ADD COLUMN luggage_bulky     smallint;

ALTER TABLE route_templates ADD CONSTRAINT route_templates_luggage_items_sane CHECK (
    (luggage_suitcases IS NULL AND luggage_cabins IS NULL AND luggage_bulky IS NULL)
    OR
    (luggage_suitcases BETWEEN 0 AND 8
     AND luggage_cabins BETWEEN 0 AND 8
     AND luggage_bulky BETWEEN 0 AND 8
     AND luggage_suitcases + luggage_cabins + luggage_bulky <= 8)
);

ALTER TABLE trip_occurrences
    ADD COLUMN luggage_suitcases smallint,
    ADD COLUMN luggage_cabins    smallint,
    ADD COLUMN luggage_bulky     smallint;

ALTER TABLE trip_occurrences ADD CONSTRAINT trip_occurrences_luggage_items_sane CHECK (
    (luggage_suitcases IS NULL AND luggage_cabins IS NULL AND luggage_bulky IS NULL)
    OR
    (luggage_suitcases BETWEEN 0 AND 8
     AND luggage_cabins BETWEEN 0 AND 8
     AND luggage_bulky BETWEEN 0 AND 8
     AND luggage_suitcases + luggage_cabins + luggage_bulky <= 8)
);

-- The optional arrays are pending offers that have not become bookings yet.
-- They are used by accept's requote pass, while every other caller uses the
-- defaults.  For legacy rows the expression is deliberately the old enum and
-- total-count check.
-- +goose StatementBegin
CREATE FUNCTION luggage_fits(
    p_occurrence uuid,
    p_item luggage_size,
    p_count int,
    p_extra_sizes luggage_size[] DEFAULT '{}',
    p_extra_counts int[] DEFAULT '{}'
)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
WITH occurrence AS (
    SELECT o.luggage, o.luggage_capacity,
           o.luggage_suitcases, o.luggage_cabins, o.luggage_bulky
      FROM trip_occurrences o
     WHERE o.id = p_occurrence
), booked AS (
    SELECT rr.luggage AS size, COALESCE(sum(b.luggage_count), 0)::int AS count
      FROM bookings b
      JOIN ride_requests rr ON rr.id = b.request_id
     WHERE b.occurrence_id = p_occurrence
       AND b.status IN ('confirmed', 'completed')
     GROUP BY rr.luggage
), extra AS (
    SELECT e.size, e.count
      FROM unnest(p_extra_sizes, p_extra_counts) AS e(size, count)
), items AS (
    SELECT size, sum(count)::int AS count
      FROM (
          SELECT size, count FROM booked
          UNION ALL SELECT p_item, p_count
          UNION ALL SELECT size, count FROM extra
      ) all_items
     GROUP BY size
), thresholds AS (
    SELECT x.size,
           CASE x.size
             WHEN 'cabin'    THEN o.luggage_cabins + o.luggage_suitcases + o.luggage_bulky
             WHEN 'suitcase' THEN o.luggage_suitcases + o.luggage_bulky
             WHEN 'bulky'    THEN o.luggage_bulky
           END AS slots
      FROM occurrence o
      CROSS JOIN (VALUES ('cabin'::luggage_size), ('suitcase'::luggage_size),
                         ('bulky'::luggage_size)) x(size)
)
SELECT CASE
    WHEN o.luggage_suitcases IS NULL
     AND o.luggage_cabins IS NULL
     AND o.luggage_bulky IS NULL
    THEN o.luggage >= p_item
     AND o.luggage_capacity - COALESCE((SELECT sum(count) FROM booked), 0) >= p_count
    ELSE NOT EXISTS (
        SELECT 1
          FROM thresholds t
         WHERE COALESCE((SELECT sum(i.count) FROM items i WHERE i.size >= t.size), 0) > t.slots
    )
END
FROM occurrence o;
$$;
-- +goose StatementEnd

-- +goose Down

DROP FUNCTION luggage_fits(uuid, luggage_size, int, luggage_size[], int[]);
ALTER TABLE trip_occurrences DROP CONSTRAINT IF EXISTS trip_occurrences_luggage_items_sane;
ALTER TABLE trip_occurrences
    DROP COLUMN IF EXISTS luggage_suitcases,
    DROP COLUMN IF EXISTS luggage_cabins,
    DROP COLUMN IF EXISTS luggage_bulky;
ALTER TABLE route_templates DROP CONSTRAINT IF EXISTS route_templates_luggage_items_sane;
ALTER TABLE route_templates
    DROP COLUMN IF EXISTS luggage_suitcases,
    DROP COLUMN IF EXISTS luggage_cabins,
    DROP COLUMN IF EXISTS luggage_bulky;
