# Slice 5: συμβόλαιο server ↔ Flutter

Additive only (the Expo app shares the API). Errors use the usual `{"error":{"code","message"}}`.

## GET /v1/trips/{id}
Passenger (own booking), added keys:
```json
{"board": {"say": "γαλάζιο", "answer": "καράβι"}, "plate_confirmed": false,
 "come_to_you": {"walk_m": 350, "walk_min": 5} | null, "trust_marked": false}
```
Driver, added keys on each `passengers[]`:
```json
{"booking_id": "uuid", "board": {"say": "γαλάζιο", "answer": "καράβι"}, "to_point_m": 350 | null,
 "come_to_you": true | false, "trust_marked": false}
```
- `board`: a word pair per booking, seen only by that passenger and the driver. The passenger says `say`, the driver answers `answer`. Fixed list of everyday Greek words; stable for the booking.
- `to_point_m`: metres from the passenger's last shared position to the pickup point; null when not shared or older than 5 minutes.
- `trust_marked`: the caller already marked that person on this trip.

## Boarding
- `POST /v1/bookings/{id}/plate-confirm` `{"matches": true|false}` → 204. Passenger of that booking only, once per booking per vehicle plate. `false` is recorded (not counted) and the app opens safety.
- A vehicle confirmed `matches` by 3 different passengers has a badge. A plate change resets the count.
- `GET /v1/me/vehicles` items add: `"plate_confirmations": 2, "badge": false, "ac": true|null`. `POST /v1/me/vehicles` accepts `"ac"`. `colour` exists already (free text).

## Safety
- `POST /v1/bookings/{id}/stop-request` → 200 `{"stop": {"label": "Φέρες", "lat": 40.89, "lon": 26.17} | null}`. Passenger only, trip under way or within its window. Notifies the driver once; repeat answers the same.
- «Στείλε πού είμαι» is an SMS from the phone itself; no server call. Report and block exist.

## Fetch («Έρχομαι εγώ σε σένα»)
- `POST /v1/bookings/{id}/come-to-you` (driver) → 200 `{"walk_m","walk_min"}`; notifies the passenger. 409 `position_not_shared`. `DELETE` cancels → 204.

## Trust
- `POST /v1/bookings/{id}/trust-mark` `{"same": true}` → 204. Either participant of the booking marks the other, from 1 hour before departure to 24 hours after. `same:false` writes no mark. One mark per pair, valid 1 year.
- `GET /v1/me/trust` → `{"checks": 2, "needed": 3, "verified": false, "checked_by": [{"name": "Άννα", "at": "2026-12-11T…"}], "ratings_count": 14, "rides_kept": 19, "rides_total": 20}`

## Plate lookup
- `GET /v1/vehicles/plate/{plate}` → `{"make","model","engine_cc","colour","first_year","insured": true|false|null,"kteo_until": "2027-06-15"|null}`; 404 `plate_not_found`; 503 `lookup_unavailable`. Fuel is not in the registry, the app asks. Behind one Go interface: mock by default (refuses production without an explicit flag), real opencar.data.gov.gr client behind config, 1 request/second, answers cached in `plate_lookups` (no VIN, no mileage). `TODO(real-service)` and a section in `docs/REAL_SERVICES.md`.

## Point photo
- `GET /v1/places/points` items add `"photo_url": "…"|null`.
- `PUT /v1/places/points/photo?point={id}` raw JPEG/PNG (same limits and re-encoding as `/v1/me/photo`), only by somebody with a booking or route at that point → 204. First photo wins until a moderator removes it.

## Client only (no server)
`net` (existing alternatives after a cancellation), `offline` (trip cached on the phone, erased when it expires), chat quick replies.
