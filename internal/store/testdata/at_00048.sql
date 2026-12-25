-- Synthetic data in the schema as of migration 00048, the one the live database
-- is at before this branch. Used by upgrade_test.go. Nobody here is real.
INSERT INTO regions (id, name, boundary, fuel_price_eur)
VALUES ('10000000-0000-4000-8000-000000000001', 'Έβρος',
        ST_Multi(ST_GeomFromText('POLYGON((25 40, 27 40, 27 42, 25 42, 25 40))', 4326)), 1.859);
INSERT INTO fuel_prices (region_id, fuel, price_eur, source)
VALUES ('10000000-0000-4000-8000-000000000001', 'petrol', 1.859, 'synthetic');

INSERT INTO users (id, phone, name, date_of_birth, home_region_id, gender, women_only, status, bio, facebook_handle) VALUES
 ('20000000-0000-4000-8000-000000000001', '+306900000001', 'Οδηγός', '1980-02-01', '10000000-0000-4000-8000-000000000001', 'female', true, 'active', 'γεια', 'odigos'),
 ('20000000-0000-4000-8000-000000000002', '+306900000002', 'Επιβάτισσα', '1990-03-02', '10000000-0000-4000-8000-000000000001', 'female', false, 'active', NULL, NULL),
 ('20000000-0000-4000-8000-000000000003', '+306900000003', 'Επιβάτης', '1975-04-03', '10000000-0000-4000-8000-000000000001', 'male', false, 'suspended', NULL, NULL),
 ('20000000-0000-4000-8000-000000000004', 'deleted:20000000-0000-4000-8000-000000000004', 'Σβησμένος', '1970-01-01', '10000000-0000-4000-8000-000000000001', NULL, false, 'deleted', NULL, NULL);

INSERT INTO driver_profiles (user_id, car_model, car_color, car_plate)
VALUES ('20000000-0000-4000-8000-000000000001', 'Toyota Yaris', 'λευκό', 'ΕΒΡ1001');
INSERT INTO vehicles (id, owner_id, make, model, fuel, engine_cc, consumption_l_100km, consumption_source, plate, colour, is_default)
VALUES ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'Toyota', 'Yaris', 'petrol', 1330, 5.6, 'dataset', 'ΕΒΡ1001', 'λευκό', true);

INSERT INTO groups (id, name, join_code, created_by)
VALUES ('31000000-0000-4000-8000-000000000001', 'Γειτονιά', 'ABCD2345', '20000000-0000-4000-8000-000000000001');
INSERT INTO group_members (group_id, user_id, role, joined_at)
VALUES ('31000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'admin', now() - interval '30 days');

INSERT INTO route_templates (id, driver_id, vehicle_id, origin, destination, origin_label, destination_label,
                             route_geom, route_km, route_min, seats, osrm_data_version, luggage, luggage_capacity, share_token)
VALUES ('40000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001',
        ST_SetSRID(ST_MakePoint(25.87, 40.85), 4326), ST_SetSRID(ST_MakePoint(26.17, 40.89), 4326), 'Αλεξανδρούπολη', 'Φέρες',
        ST_GeomFromText('LINESTRING(25.87 40.85, 26.17 40.89)', 4326), 30, 30, 3, 'synthetic', 'cabin', 2, 'synthetic-route-token-0001');
INSERT INTO route_schedules (template_id, kind, weekdays, depart_earliest, depart_latest, effective_from)
VALUES ('40000000-0000-4000-8000-000000000001', 'recurring', '{1,3}', '07:30', '08:00', '2026-01-01');

INSERT INTO trip_occurrences (id, template_id, vehicle_id, service_date, depart_earliest, depart_latest, seats_total, seats_free,
                              status, template_revision, route_geom, route_km, route_min, pricing_mode)
SELECT v.id::uuid, t.id, t.vehicle_id, v.day::date, v.day::timestamptz, v.day::timestamptz + interval '30 minutes', 3, v.free,
       v.status, 1, t.route_geom, t.route_km, t.route_min, 'formula'
  FROM route_templates t,
       (VALUES ('50000000-0000-4000-8000-000000000001', '2026-11-02 07:30+02', 2, 'completed'),
               ('50000000-0000-4000-8000-000000000002', '2031-06-02 07:30+03', 2, 'scheduled')) v(id, day, free, status);

INSERT INTO ride_requests (id, passenger_id, origin, destination, origin_label, destination_label, window_start, window_end, seats, kind, status)
SELECT v.id::uuid, v.who::uuid, ST_SetSRID(ST_MakePoint(25.88, 40.851), 4326), ST_SetSRID(ST_MakePoint(26.17, 40.89), 4326),
       'Λουτρός', 'Φέρες', v.at::timestamptz, v.at::timestamptz + interval '2 hours', 1, 'open', v.status
  FROM (VALUES ('60000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000002', '2026-11-02 07:00+02', 'matched'),
               ('60000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', '2031-06-02 07:00+03', 'matched'),
               ('60000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000003', '2031-06-02 07:00+03', 'asking')) v(id, who, at, status);

INSERT INTO asks (id, request_id, occurrence_id, detour_min, detour_km, pickup_point, dropoff_point, suggested_price_eur,
                  itinerary_version, status, expires_at)
SELECT v.id::uuid, r.id, v.trip::uuid, 4, 1.5, r.origin, r.destination, 3.5, 1, v.status, r.window_start
  FROM (VALUES ('70000000-0000-4000-8000-000000000001', '60000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'accepted'),
               ('70000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000002', 'accepted'),
               ('70000000-0000-4000-8000-000000000003', '60000000-0000-4000-8000-000000000003', '50000000-0000-4000-8000-000000000002', 'pending'))
       v(id, req, trip, status)
  JOIN ride_requests r ON r.id = v.req::uuid;

INSERT INTO bookings (id, occurrence_id, request_id, passenger_id, ask_id, seats, price_eur, pickup_point, dropoff_point,
                      status, driver_confirmed, passenger_confirmed, luggage_count)
SELECT v.id::uuid, a.occurrence_id, a.request_id, r.passenger_id, a.id, 1, 3.5, a.pickup_point, a.dropoff_point,
       v.status, v.done, v.done, 0
  FROM (VALUES ('80000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000001', 'completed', true),
               ('80000000-0000-4000-8000-000000000002', '70000000-0000-4000-8000-000000000002', 'confirmed', false))
       v(id, ask, status, done)
  JOIN asks a ON a.id = v.ask::uuid
  JOIN ride_requests r ON r.id = a.request_id;

INSERT INTO ratings (booking_id, rater_id, ratee_id, stars, tag)
VALUES ('80000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000001', 5, 'στην ώρα'),
       ('80000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000002', 4, NULL);
INSERT INTO trip_messages (occurrence_id, sender_id, body)
VALUES ('50000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 'Καλημέρα');
INSERT INTO trip_shares (token, occurrence_id, passenger_id)
VALUES ('synthetic-trip-token-000001', '50000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002');
INSERT INTO blocks (blocker_id, blocked_id)
VALUES ('20000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000003');
INSERT INTO reports (reporter_id, reported_id, reason)
VALUES ('20000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000003', 'synthetic');
INSERT INTO account_actions (user_id, action, reason)
VALUES ('20000000-0000-4000-8000-000000000003', 'suspend', 'synthetic');
INSERT INTO push_tokens (token, user_id, platform)
VALUES ('ExponentPushToken[synthetic]', '20000000-0000-4000-8000-000000000001', 'android');
INSERT INTO refresh_tokens (user_id, token_hash, family_id, expires_at)
VALUES ('20000000-0000-4000-8000-000000000001', 'synthetic-hash', gen_random_uuid(), now() + interval '30 days');
INSERT INTO invite_codes (code, created_by, max_uses, used_count)
VALUES ('INVITE22', '20000000-0000-4000-8000-000000000001', 5, 1);
INSERT INTO user_preferences (user_id, tag)
VALUES ('20000000-0000-4000-8000-000000000001', 'no_smoking');
INSERT INTO outbox (kind, payload, idempotency_key, run_after)
VALUES ('synthetic', '{}', 'synthetic-1', now() + interval '1 day');
