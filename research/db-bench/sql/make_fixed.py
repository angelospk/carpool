# Run from research/db-bench: rewrites the app query into the fixed one.
g=open('sql/gross_app.sql').read()
# 1. a constant radius (the schema's maximum, 3 km) lets the geography index run once
a=g.index("WITH cand AS (")
g=g[:a]+"""WITH near AS MATERIALIZED (
	SELECT o.id FROM trip_occurrences o
	WHERE o.status = 'scheduled'
	  AND (o.drive_set_at IS NOT NULL OR (o.depart_earliest <= $4 AND o.depart_latest >= $3))
	  AND ST_DWithin(o.route_geom::geography, $1::geography, 3000)
	  AND ST_DWithin(o.route_geom::geography, $2::geography, 3000)
), cand AS ("""+g[a+len("WITH cand AS ("):]
g=g.replace("FROM trip_occurrences o\n\tJOIN route_templates  t","FROM near\n\tJOIN trip_occurrences o ON o.id = near.id\n\tJOIN route_templates  t",1)
assert "FROM near" in g
# 2. start from the passenger's own seats and offers, not from every occurrence
a=g.rindex("AND ($7::uuid IS NULL",0,g.index("trip_occurrences ho"))
b=g.index("  -- The whole car",a)
g=g[:a]+"""AND ($7::uuid IS NULL OR NOT EXISTS (
	    SELECT 1 FROM (
	      SELECT hb.occurrence_id FROM bookings hb WHERE hb.passenger_id = $7::uuid AND hb.status = 'confirmed'
	      UNION ALL
	      SELECT ha.occurrence_id FROM ride_requests hr JOIN asks ha ON ha.request_id = hr.id
	       WHERE hr.passenger_id = $7::uuid AND ha.status = 'pending' AND ha.expires_at > $13) held
	    JOIN trip_occurrences ho ON ho.id = held.occurrence_id
	    WHERE ho.depart_earliest < o.depart_latest + o.route_min * interval '1 minute'
	      AND o.depart_earliest < ho.depart_latest + ho.route_min * interval '1 minute'))
"""+g[b:]
open('sql/gross_app_fixed.sql','w').write(g)
