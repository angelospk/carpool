
WITH trip AS (
	SELECT o.id, o.route_geom, o.seats_free, o.luggage,
	       o.depart_earliest, o.depart_latest, o.drive_set_at, o.route_min, o.detour_min, o.drive_detour_min,
	       t.driver_id, d.notify_radius_km
	FROM trip_occurrences o
	JOIN route_templates t ON t.id = o.template_id
	JOIN driver_profiles d ON d.user_id = t.driver_id
	-- Checked once here rather than per candidate: there is one driver.
	JOIN users du ON du.id = t.driver_id AND du.status = 'active'
	WHERE o.id = $1
	  AND o.status = 'scheduled'
	  -- The mirror of the forward filter: a retired route keeps the departures
	  -- somebody has a seat on, and takes nobody new on them.
	  AND t.active
	  -- The mirror of the same clause in the forward filter. A seat comes back
	  -- whenever a booking is cancelled, including ten minutes after the car
	  -- left, and that wake offered the seat to everybody still waiting on the
	  -- corridor.
	  AND ((o.drive_set_at IS NULL AND o.depart_earliest > $2)
	      OR (o.drive_set_at IS NOT NULL AND o.offers_until > $2))
	  AND NOT d.notifications_muted
)
SELECT rr.id
FROM ride_requests rr
JOIN trip ON true
-- The mirror of the driver check above. A suspended passenger's request stays
-- in the table until the cascade withdraws it, and a wake that arrives first
-- would otherwise hand a driver a real seat for somebody who cannot open the
-- app to agree a meeting point, answer a message, or say they are not coming.
JOIN users pu ON pu.id = rr.passenger_id AND pu.status = 'active'
WHERE rr.status IN ('open')
  -- A weekend request is never asked about: the driver offers first, from the
  -- publish screen. Left in, it would be woken and counted for a nudge, and it
  -- would use up the wake's few slots before the requests AskNext does ask.
  AND rr.weekend_plan_id IS NULL
  -- Read from the window rather than the status. A request whose time has
  -- passed is only marked expired when the sweeper next runs, and waking it in
  -- between would offer somebody a lift to a journey they have already made or
  -- given up on.
  AND rr.window_end > $2
  -- A drive is compared with when the car reaches the passenger, not when it
  -- leaves; the forward filter does that, and this side stays looser.
  -- Inclusive, as in the forward filter: a window that ends at 10:00 takes
  -- a driver leaving at 10:00.
  AND (trip.drive_set_at IS NOT NULL OR (rr.window_start <= trip.depart_latest
                                         AND rr.window_end >= trip.depart_earliest))
  AND rr.passenger_id <> trip.driver_id
  AND rr.seats <= trip.seats_free - COALESCE((
		SELECT sum(rr.seats)
		FROM asks a
		JOIN ride_requests rr ON rr.id = a.request_id
		WHERE a.occurrence_id = trip.id
		  AND a.status = 'pending'
		  AND a.expires_at > $2), 0) + 0
  AND trip.luggage >= rr.luggage
  -- A repeat named the trip it wants; it is woken by that trip and no other.
  -- Excluding targeted requests altogether would be a false negative: one whose
  -- named trip was full when it was made has never been asked at all.
  AND (rr.kind = 'open' OR rr.target_occurrence_id = trip.id)
  AND NOT EXISTS (
        SELECT 1 FROM asks a
        WHERE a.request_id = rr.id AND a.occurrence_id = trip.id
          AND a.status IN ('pending','accepted','declined','expired','cancelled'))
  -- The mirrors of the forward filter: nobody is offered a departure they
  -- already have a seat on, and a passenger who wants women drivers only is
  -- not woken by anybody else.
  AND NOT EXISTS (
        SELECT 1 FROM bookings bk
        WHERE bk.occurrence_id = trip.id AND bk.passenger_id = rr.passenger_id)
	  AND ride_allowed(trip.driver_id, rr.passenger_id, trip.id)
  AND NOT EXISTS (
        SELECT 1 FROM blocks b
        WHERE (b.blocker_id = trip.driver_id AND b.blocked_id = rr.passenger_id)
           OR (b.blocker_id = rr.passenger_id AND b.blocked_id = trip.driver_id))
  AND ST_DWithin(trip.route_geom::geography, rr.origin::geography,
                 trip.notify_radius_km * 1000)
  AND ST_DWithin(trip.route_geom::geography, rr.destination::geography,
                 trip.notify_radius_km * 1000)
  -- Same direction along the driver's line, which is what rejects the return
  -- leg and the road that merely crosses this one.
  AND ST_LineLocatePoint(trip.route_geom, ST_ClosestPoint(trip.route_geom, rr.origin))
    < ST_LineLocatePoint(trip.route_geom, ST_ClosestPoint(trip.route_geom, rr.destination))

  -- bench: visibility layers and mutual ally, mirrored
  AND (EXISTS (SELECT 1 FROM route_templates t2 JOIN trip_occurrences o2 ON o2.template_id = t2.id
        WHERE o2.id = trip.id AND (t2.layer = 2
          OR EXISTS (SELECT 1 FROM bench_favourites f WHERE f.owner_id = trip.driver_id AND f.other_id = rr.passenger_id)
          OR (t2.layer = 1 AND EXISTS (SELECT 1 FROM group_members gm WHERE gm.group_id = t2.group_id AND gm.user_id = rr.passenger_id AND gm.left_at IS NULL)))))
  AND (rr.layer = 2
       OR EXISTS (SELECT 1 FROM bench_favourites f WHERE f.owner_id = rr.passenger_id AND f.other_id = trip.driver_id)
       OR (rr.layer = 1 AND EXISTS (SELECT 1 FROM group_members x JOIN group_members y ON y.group_id = x.group_id
             WHERE x.user_id = rr.passenger_id AND y.user_id = trip.driver_id AND x.left_at IS NULL AND y.left_at IS NULL)))
  AND (NOT rr.ally OR EXISTS (SELECT 1 FROM users u WHERE u.id = trip.driver_id AND u.ally))
-- Longest wait first, then a stable tie-break. With a limit in play this
-- decides who makes the shortlist at all, so it is fairness rather than
-- presentation: best-match-first would let somebody on an awkward corner of the
-- corridor be passed over for ever.
ORDER BY rr.created_at, rr.id
LIMIT $3
