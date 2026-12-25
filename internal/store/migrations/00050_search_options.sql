-- +goose Up

-- What a search can say beyond two places and a window.
ALTER TABLE ride_requests
    ADD COLUMN pet boolean NOT NULL DEFAULT false,
    ADD COLUMN wheelchair boolean NOT NULL DEFAULT false,
    ADD COLUMN latest_arrival timestamptz,
    -- The car the passenger picked from the list: asked first, not exclusively.
    ADD COLUMN preferred_occurrence_id uuid REFERENCES trip_occurrences(id) ON DELETE SET NULL;

-- One animal per person: a card filled once and shown to drivers.
CREATE TABLE pets (
    user_id    uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    species    text NOT NULL CHECK (species IN ('dog', 'cat', 'other')),
    size       text NOT NULL CHECK (size IN ('small', 'medium', 'large')),
    name       text NOT NULL DEFAULT '' CHECK (char_length(name) <= 40),
    caged      boolean NOT NULL DEFAULT false,
    note       text NOT NULL DEFAULT '' CHECK (char_length(note) <= 200),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- A driver who ticked "no pets" is never asked about one. Shared by search,
-- the offers to waiting passengers and the list a passenger chooses from.
CREATE FUNCTION pet_allowed(p_driver uuid, p_pet boolean)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
SELECT NOT coalesce(p_pet, false) OR NOT EXISTS (
    SELECT 1 FROM user_preferences WHERE user_id = p_driver AND tag = 'no_pets'
)
$$;

-- +goose Down

DROP FUNCTION pet_allowed(uuid, boolean);
DROP TABLE pets;
ALTER TABLE ride_requests
    DROP COLUMN preferred_occurrence_id,
    DROP COLUMN latest_arrival,
    DROP COLUMN wheelchair,
    DROP COLUMN pet;
