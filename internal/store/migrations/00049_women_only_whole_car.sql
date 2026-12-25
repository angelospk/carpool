-- +goose Up

ALTER TABLE users ADD COLUMN women_only_nb boolean NOT NULL DEFAULT false;

-- Keep old rows valid, then widen the vocabulary and replace the old
-- female-only invariant with the two supported settings.
UPDATE users
SET women_only = false
WHERE women_only AND gender IS DISTINCT FROM 'female';

ALTER TABLE users DROP CONSTRAINT users_gender_check;
ALTER TABLE users ADD CONSTRAINT users_gender_check
    CHECK (gender IN ('female', 'male', 'non_binary', 'other'));
ALTER TABLE users DROP CONSTRAINT users_women_only_female;
ALTER TABLE users ADD CONSTRAINT users_women_only_gender
    CHECK (NOT women_only OR gender = 'female'
           OR (gender = 'non_binary' AND women_only_nb));
ALTER TABLE users ADD CONSTRAINT users_women_only_nb_gender
    CHECK (NOT women_only_nb OR gender = 'non_binary');

-- The single admission rule is shared by search, offers and booking. The
-- occurrence is nullable for searches that have no trip yet.
CREATE FUNCTION ride_allowed(p_driver uuid, p_passenger uuid, p_occurrence uuid)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
WITH people AS (
    SELECT DISTINCT person_id
    FROM (
        VALUES (p_driver), (p_passenger)
    ) AS requested(person_id)
    WHERE person_id IS NOT NULL
    UNION
    SELECT DISTINCT b.passenger_id
    FROM bookings b
    WHERE b.occurrence_id = p_occurrence
      AND b.status IN ('confirmed', 'completed')
), profiles AS (
    SELECT u.id, u.gender, u.women_only, u.women_only_nb
    FROM users u
    JOIN people p ON p.person_id = u.id
)
SELECT NOT EXISTS (
    SELECT 1
    FROM profiles restricted
    WHERE restricted.women_only
      AND EXISTS (
          SELECT 1
          FROM profiles other
          WHERE other.id <> restricted.id
            AND (other.gender IS NULL OR NOT (
                other.gender = 'female'
                OR (other.gender = 'non_binary' AND restricted.women_only_nb)
            ))
      )
)
$$;

-- +goose Down

DROP FUNCTION ride_allowed(uuid, uuid, uuid);
ALTER TABLE users DROP CONSTRAINT users_women_only_nb_gender;
ALTER TABLE users DROP CONSTRAINT users_women_only_gender;

-- Map the widened value back to the old vocabulary before restoring its check.
-- A woman's «women only» is valid there and stays; only non-binary loses it.
UPDATE users
SET gender = CASE WHEN gender = 'non_binary' THEN 'other' ELSE gender END,
    women_only = women_only AND gender IS NOT DISTINCT FROM 'female',
    women_only_nb = false;

ALTER TABLE users DROP CONSTRAINT users_gender_check;
ALTER TABLE users ADD CONSTRAINT users_gender_check
    CHECK (gender IN ('female', 'male', 'other'));
ALTER TABLE users ADD CONSTRAINT users_women_only_female
    CHECK (NOT women_only OR gender = 'female');
ALTER TABLE users DROP COLUMN women_only_nb;
