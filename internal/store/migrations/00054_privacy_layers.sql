-- +goose Up

-- Who finds whom (IDEAS §1). A person with no row has the defaults: everybody
-- in the app, both ways, and no filter.
CREATE TABLE user_privacy (
    user_id       uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    -- 1 favourites, 2 my groups, 3 everybody in the app, 4 also outside it.
    seen_layer    smallint NOT NULL DEFAULT 3 CHECK (seen_layer BETWEEN 1 AND 4),
    find_layer    smallint NOT NULL DEFAULT 3 CHECK (find_layer BETWEEN 1 AND 4),
    verified_only boolean NOT NULL DEFAULT false,
    -- Sensitive (GDPR art. 9): explicit, never logged, gone with the account.
    ally          boolean NOT NULL DEFAULT false,
    allies_only   boolean NOT NULL DEFAULT false,
    updated_at    timestamptz NOT NULL DEFAULT now(),
    -- Mutual: only an ally can ask for allies, or the filter would be a way
    -- to find out who is one.
    CHECK (NOT allies_only OR ally)
);

CREATE TABLE favorites (
    user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    favorite_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, favorite_id),
    CHECK (user_id <> favorite_id)
);

-- "I saw their identity in their Wallet". No document, no number.
CREATE TABLE trust_marks (
    user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    by_user       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    occurrence_id uuid REFERENCES trip_occurrences(id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    expires_at    timestamptz NOT NULL,
    PRIMARY KEY (user_id, by_user),
    CHECK (user_id <> by_user)
);

-- "Ταξιδεύω έτσι". value is the position of the chosen answer, 0 to 2.
CREATE TABLE travel_prefs (
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    topic   text NOT NULL CHECK (topic IN ('smoking', 'pets', 'talk', 'music', 'ac')),
    value   smallint NOT NULL CHECK (value BETWEEN 0 AND 2),
    must    boolean NOT NULL DEFAULT false,
    PRIMARY KEY (user_id, topic)
);

-- What one route or one search says differently from the profile: layer,
-- verified_only, women_only, allies_only. NULL is the profile.
ALTER TABLE route_templates ADD COLUMN visibility jsonb;
ALTER TABLE ride_requests ADD COLUMN visibility jsonb;

ALTER TABLE group_members ADD COLUMN muted boolean NOT NULL DEFAULT false;

-- One "who should know" message per person per ride, however many groups they
-- share with whoever sent it.
CREATE TABLE announcements (
    ride_id    uuid NOT NULL,
    user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (ride_id, user_id)
);

-- How close the other person is to me: 1 a favourite, 2 in one of my groups,
-- 3 anybody.
-- +goose StatementBegin
CREATE FUNCTION circle_rank(p_me uuid, p_other uuid)
RETURNS int
LANGUAGE sql
STABLE
AS $$
SELECT CASE
    WHEN EXISTS (SELECT 1 FROM favorites WHERE user_id = p_me AND favorite_id = p_other) THEN 1
    WHEN EXISTS (SELECT 1 FROM group_members a
                   JOIN group_members b ON b.group_id = a.group_id AND b.left_at IS NULL
                  WHERE a.user_id = p_me AND a.left_at IS NULL AND b.user_id = p_other) THEN 2
    ELSE 3
END
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION is_verified(p_user uuid)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
SELECT count(*) >= 3 FROM trust_marks WHERE user_id = p_user AND expires_at > now()
$$;
-- +goose StatementEnd

-- The single admission rule, shared by search, offers, counts and booking.
-- p_passenger is the person asking for a seat and p_vis what their search says
-- differently from their profile. The driver's side comes from the route:
-- p_template, or the template of p_occurrence.
--
-- Women only, allies only, verified only and the "must" preferences are about
-- the whole car. The layer is between the driver and the passenger.
DROP FUNCTION ride_allowed(uuid, uuid, uuid);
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
WITH route AS (
    SELECT visibility FROM route_templates
     WHERE id = COALESCE(p_template, (SELECT template_id FROM trip_occurrences WHERE id = p_occurrence))
), people AS (
    SELECT p_driver AS id, (SELECT visibility FROM route) AS vis, 'driver' AS role
    UNION ALL
    SELECT p_passenger, p_vis, 'passenger'
    UNION ALL
    SELECT b.passenger_id, rr.visibility, 'rider'
      FROM bookings b
      JOIN ride_requests rr ON rr.id = b.request_id
     WHERE b.occurrence_id = p_occurrence
       AND b.status IN ('confirmed', 'completed')
       AND b.passenger_id IS DISTINCT FROM p_passenger
), settled AS (
    SELECT u.id, pe.role, u.gender, u.women_only_nb,
           COALESCE((pe.vis->>'women_only')::boolean, u.women_only) AS women_only,
           COALESCE((pe.vis->>'verified_only')::boolean, s.verified_only, false) AS verified_only,
           COALESCE(s.ally, false) AS ally,
           COALESCE(s.ally, false)
               AND COALESCE((pe.vis->>'allies_only')::boolean, s.allies_only, false) AS allies_only,
           COALESCE((pe.vis->>'layer')::int,
                    CASE WHEN pe.role = 'driver' THEN s.seen_layer ELSE s.find_layer END,
                    3) AS layer
      FROM people pe
      JOIN users u ON u.id = pe.id
      LEFT JOIN user_privacy s ON s.user_id = pe.id
)
SELECT NOT EXISTS (
    SELECT 1
      FROM settled me
      JOIN settled other ON other.id <> me.id
     WHERE 'passenger' IN (me.role, other.role)
       AND (
            (me.women_only AND (other.gender IS NULL OR NOT (
                other.gender = 'female'
                OR (other.gender = 'non_binary' AND me.women_only_nb))))
         OR (me.allies_only AND NOT other.ally)
         OR (me.verified_only AND circle_rank(me.id, other.id) > 2 AND NOT is_verified(other.id))
         OR ('rider' NOT IN (me.role, other.role) AND circle_rank(me.id, other.id) > me.layer)
         OR EXISTS (
              SELECT 1
                FROM travel_prefs mine
                JOIN travel_prefs theirs ON theirs.user_id = other.id AND theirs.topic = mine.topic
               WHERE mine.user_id = me.id AND mine.must AND mine.value <> theirs.value
                 AND NOT (mine.topic = 'ac' AND 1 IN (mine.value, theirs.value)))
       )
)
$$;
-- +goose StatementEnd

-- Whether a route (p_as_driver) or a search may be counted or shown to people
-- it was not matched with.
-- +goose StatementBegin
CREATE FUNCTION listed_openly(p_user uuid, p_vis jsonb, p_as_driver boolean)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
SELECT COALESCE((p_vis->>'layer')::int,
                CASE WHEN p_as_driver THEN s.seen_layer ELSE s.find_layer END, 3) >= 3
   AND NOT COALESCE((p_vis->>'women_only')::boolean, u.women_only)
   AND NOT COALESCE((p_vis->>'verified_only')::boolean, s.verified_only, false)
   AND NOT COALESCE((p_vis->>'allies_only')::boolean, s.allies_only, false)
  FROM users u
  LEFT JOIN user_privacy s ON s.user_id = u.id
 WHERE u.id = p_user
$$;
-- +goose StatementEnd

-- +goose Down

DROP FUNCTION listed_openly(uuid, jsonb, boolean);
DROP FUNCTION ride_allowed(uuid, uuid, uuid, jsonb, uuid);
-- +goose StatementBegin
CREATE FUNCTION ride_allowed(p_driver uuid, p_passenger uuid, p_occurrence uuid)
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
WITH people AS (
    SELECT DISTINCT person_id
    FROM (VALUES (p_driver), (p_passenger)) AS requested(person_id)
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
-- +goose StatementEnd
DROP FUNCTION is_verified(uuid);
DROP FUNCTION circle_rank(uuid, uuid);
DROP TABLE announcements;
ALTER TABLE group_members DROP COLUMN muted;
ALTER TABLE ride_requests DROP COLUMN visibility;
ALTER TABLE route_templates DROP COLUMN visibility;
DROP TABLE travel_prefs;
DROP TABLE trust_marks;
DROP TABLE favorites;
DROP TABLE user_privacy;
