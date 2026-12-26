
WITH near AS MATERIALIZED (
	SELECT o.id FROM trip_occurrences o
	WHERE o.status = 'scheduled'
	  AND (o.drive_set_at IS NOT NULL OR (o.depart_earliest <= $4 AND o.depart_latest >= $3))
	  AND ST_DWithin(o.route_geom::geography, $1::geography, 3000)
	  AND ST_DWithin(o.route_geom::geography, $2::geography, 3000)
), cand AS (
	SELECT o.id                AS occurrence_id,
	       t.driver_id         AS driver_id,
	       o.route_geom        AS route_geom,
	       o.route_km          AS route_km,
	       o.route_min         AS route_min,
	       o.seats_free        AS seats_free,
	       o.itinerary_version AS itinerary_version,
	       d.notify_radius_km  AS notify_radius_km,
	       o.allow_stops       AS allow_stops,
	       o.detour_km         AS detour_km,
	       o.detour_min        AS detour_min,
	       o.drive_set_at      AS drive_set_at,
	       o.drive_detour_min  AS drive_detour_min,
	       (CASE WHEN o.depart_earliest > $13 THEN o.depart_earliest ELSE car.seen END) AS from_at,
	       (CASE WHEN o.depart_earliest > $13 THEN 0 ELSE car.f END) AS from_f
	FROM near
	JOIN trip_occurrences o ON o.id = near.id
	JOIN route_templates  t ON t.id = o.template_id
	JOIN driver_profiles  d ON d.user_id = t.driver_id
	-- Somebody who is suspended or gone is not a driver anybody can be sent to.
	-- The suspension cascade already calls off their departures, so in an
	-- unbroken system this changes nothing; it is here because the cascade is a
	-- list of the things somebody thought of, and a matcher that reads the
	-- occurrence's status but never the person's has no way of noticing when
	-- that list is short. 'active' rather than <> 'suspended', so a state added
	-- later is excluded until somebody decides otherwise.
	JOIN users du ON du.id = t.driver_id AND du.status = 'active'
	LEFT JOIN LATERAL (
		SELECT ST_LineLocatePoint(o.route_geom, ST_SetSRID(ST_MakePoint(p.lon, p.lat), 4326)) AS f, p.observed_at AS seen
		  FROM trip_live_positions p
		  JOIN route_templates rt ON rt.id = o.template_id
		 WHERE p.occurrence_id = o.id AND p.user_id = rt.driver_id
		   AND p.observed_at > ($13)::timestamptz - interval '2 minutes'
		   AND p.accuracy_m <= 200
		   AND ST_DWithin(o.route_geom::geography, ST_SetSRID(ST_MakePoint(p.lon, p.lat), 4326)::geography, 300)) car ON true
	WHERE o.status = 'scheduled'
	  -- Retiring a route keeps the departures somebody has a seat on, so the
	  -- seat is honoured. It takes nobody new on them: the driver withdrew the
	  -- route, and after an edit the replacement carries the new seat count.
	  AND t.active
	  AND o.seats_free - COALESCE((
		SELECT sum(rr.seats)
		FROM asks a
		JOIN ride_requests rr ON rr.id = a.request_id
		WHERE a.occurrence_id = o.id
		  AND a.status = 'pending'
		  AND a.expires_at > $13), 0) >= $5
	  -- Excluded rather than ranked down. An ask a driver will certainly
	  -- refuse costs them a notification and the passenger a wait, and the
	  -- enum's own order is what "will certainly refuse" means.
	  AND o.luggage >= $9::luggage_size
	  -- And enough places for that many of them. Advisory only: what a search
	  -- shows can be out of date by the time somebody acts on it, and the
	  -- booking recomputes this under the occurrence lock. Here it stops the
	  -- driver being asked about a boot that is already full.
	  AND o.luggage_capacity - COALESCE((
	        SELECT sum(b.luggage_count) FROM bookings b
	        WHERE b.occurrence_id = o.id AND b.status IN ('confirmed', 'completed')
	      ), 0) >= $10
	  -- A drive is held to DriveReady below instead, which compares the
	  -- passenger's window with when the car reaches them. Comparing it with
	  -- the departure would turn away everybody further down the road whose
	  -- window opens after the car leaves its origin.
	  AND (o.drive_set_at IS NOT NULL OR (o.depart_earliest <= $4 AND o.depart_latest >= $3))
	  -- And it has not gone yet. The two lines above compare the departure
	  -- against the *request's* window, which is written once and never moves:
	  -- one driver is asked at a time with half an hour to answer, so a request
	  -- naming a morning is still being matched well into that morning, and
	  -- every departure inside its window that had already left stayed a
	  -- candidate. depart_earliest is what the rest of the app already means by
	  -- departed — the moment a pair may confirm the ride, and the moment the
	  -- driver may no longer call it off — so it is what is used here.
	  AND ((o.drive_set_at IS NULL AND o.depart_earliest > $13)
	      OR (o.drive_set_at IS NOT NULL AND o.offers_until > $13))
	  AND NOT d.notifications_muted
	  AND ST_DWithin(o.route_geom::geography, $1::geography, d.notify_radius_km * 1000)
	  AND ST_DWithin(o.route_geom::geography, $2::geography, d.notify_radius_km * 1000)
	  AND ($7::uuid IS NULL OR t.driver_id <> $7::uuid)
	  AND ($7::uuid IS NULL OR NOT EXISTS (
	        SELECT 1 FROM blocks b
	        WHERE (b.blocker_id = t.driver_id AND b.blocked_id = $7::uuid)
	           OR (b.blocker_id = $7::uuid    AND b.blocked_id = t.driver_id)))
	  -- Not a departure the passenger already has a seat on, under any
	  -- status: bookings are unique per occurrence and passenger, so the
	  -- driver could only be asked about something they cannot accept.
	  AND ($7::uuid IS NULL OR NOT EXISTS (
	        SELECT 1 FROM bookings bk
	        WHERE bk.occurrence_id = o.id AND bk.passenger_id = $7::uuid))
	  -- Nor one that overlaps a trip the passenger already has a seat on or is
	  -- being asked about. createAsk asks again under the passenger's lock.
	  AND ($7::uuid IS NULL OR NOT EXISTS (
	    SELECT 1 FROM (
	      SELECT hb.occurrence_id FROM bookings hb WHERE hb.passenger_id = $7::uuid AND hb.status = 'confirmed'
	      UNION ALL
	      SELECT ha.occurrence_id FROM ride_requests hr JOIN asks ha ON ha.request_id = hr.id
	       WHERE hr.passenger_id = $7::uuid AND ha.status = 'pending' AND ha.expires_at > $13) held
	    JOIN trip_occurrences ho ON ho.id = held.occurrence_id
	    WHERE ho.depart_earliest < o.depart_latest + o.route_min * interval '1 minute'
	      AND o.depart_earliest < ho.depart_latest + ho.route_min * interval '1 minute'))
  -- The whole car, including already booked passengers, must satisfy every
	  -- women-only preference. The same function is used at admission.
	  AND ($7::uuid IS NULL OR ride_allowed(t.driver_id, $7::uuid, o.id))
	  -- bench: visibility layers (who sees the driver, who the passenger wants), mutual ally
  AND (t.layer = 2
       OR EXISTS (SELECT 1 FROM bench_favourites f WHERE f.owner_id = t.driver_id AND f.other_id = $7::uuid)
       OR (t.layer = 1 AND EXISTS (SELECT 1 FROM group_members gm WHERE gm.group_id = t.group_id AND gm.user_id = $7::uuid AND gm.left_at IS NULL)))
  AND ($14::int = 2
       OR EXISTS (SELECT 1 FROM bench_favourites f WHERE f.owner_id = $7::uuid AND f.other_id = t.driver_id)
       OR ($14::int = 1 AND EXISTS (SELECT 1 FROM group_members x JOIN group_members y ON y.group_id = x.group_id
             WHERE x.user_id = $7::uuid AND y.user_id = t.driver_id AND x.left_at IS NULL AND y.left_at IS NULL)))
  AND (NOT $15::bool OR du.ally)
  -- Both of these are inside the filter rather than applied to its results,
	  -- so that a spent or unwanted occurrence never occupies a place under the
	  -- LIMIT that a reachable one needed.
	  AND ($11::uuid IS NULL OR NOT EXISTS (
	        SELECT 1 FROM asks a
	        WHERE a.request_id = $11::uuid AND a.occurrence_id = o.id))
	  AND ($12::uuid IS NULL OR o.id = $12::uuid)
), located AS (
	SELECT occurrence_id, driver_id, route_km, route_min, seats_free, itinerary_version,
	       allow_stops, detour_km, detour_min, drive_set_at, drive_detour_min, from_at, from_f,
	       ST_LineLocatePoint(route_geom, ST_ClosestPoint(route_geom, $1)) AS f_o,
	       ST_LineLocatePoint(route_geom, ST_ClosestPoint(route_geom, $2)) AS f_d,
	       ST_Distance(route_geom::geography, $1::geography) AS walk_m
	FROM cand
)
SELECT occurrence_id, driver_id, f_o, f_d,
       (f_d - f_o) * route_km AS shared_km,
       route_km, route_min, allow_stops, detour_km, detour_min, drive_detour_min, seats_free, itinerary_version
FROM located
WHERE f_o < f_d
  AND (f_d - f_o) * route_km >= GREATEST(1.0, 0.2 * $6)
  -- A drive knows when the car reaches the pickup, so it is held to the rule
  -- the scheduled window cannot express: the passenger is there first and is
  -- still there when it comes. Without a drive the window overlap above is all
  -- there is to go on, and it stays the whole test.
  AND (drive_set_at IS NULL OR (GREATEST($3, $13) <= ((from_at + ((f_o - from_f) * route_min) * interval '1 minute') - (3 + walk_m / 80.0) * interval '1 minute')
	     AND (from_at + ((f_o - from_f) * route_min) * interval '1 minute') + (COALESCE(drive_detour_min + 4, detour_min)) * interval '1 minute' <= $4))
ORDER BY (f_d - f_o) * route_km DESC, occurrence_id
LIMIT $8
