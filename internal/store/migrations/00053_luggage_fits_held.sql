-- +goose Up

-- A boot with only a total ignored the offers requote had already kept, so two
-- waiting passengers could both be promised the last place.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION luggage_fits(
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
     AND o.luggage_capacity - COALESCE((SELECT sum(count) FROM booked), 0)
                            - COALESCE((SELECT sum(count) FROM extra), 0) >= p_count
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION luggage_fits(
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
