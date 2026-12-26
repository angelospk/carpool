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
- `car_model`, `car_color`, `car_plate` of the driver (and the shared trip page) are now those of the car the departure goes out in, when it is not the profile's car.
- New 409 code `not_now`: the request is outside the time of the trip.

## Boarding
- `POST /v1/bookings/{id}/plate-confirm` `{"matches": true|false}` → 204. Passenger of that booking only, once per booking per vehicle plate. `false` is recorded (not counted) and the app opens safety. The first answer stands; a repeat is 204 and changes nothing. Allowed from the opening of the live window (30 minutes before departure) onwards, else 409 `not_now`.
- A vehicle confirmed `matches` by 3 different passengers has a badge. A plate change resets the count.
- `GET /v1/me/vehicles` items add: `"plate_confirmations": 2, "badge": false, "ac": true|null`. `POST /v1/me/vehicles` accepts `"ac"`. `colour` exists already (free text).

## Safety
- `POST /v1/bookings/{id}/stop-request` → 200 `{"stop": {"label": "Φέρες", "lat": 40.89, "lon": 26.17} | null}`. Passenger only, trip under way or within its window. Notifies the driver once; repeat answers the same. The stop is the nearest meeting point (within 10 km) to the driver's fresh position, else to the passenger's; `null` when neither is shared. Outside the window: 409 `not_now`. Push event `stop_requested`.
- «Στείλε πού είμαι» is an SMS from the phone itself; no server call. Report and block exist.

## Fetch («Έρχομαι εγώ σε σένα»)
- `POST /v1/bookings/{id}/come-to-you` (driver) → 200 `{"walk_m","walk_min"}`; notifies the passenger. 409 `position_not_shared` (no position in the last 5 minutes). 409 `not_now` after «Τέλος» or on a cancelled trip. Distances are straight lines; `walk_min` is at 70 m/min. A repeat answers the same and notifies nobody. `DELETE` cancels → 204 and tells the passenger to go to the pickup. Push events `driver_coming`, `driver_not_coming`. These and `stop_requested` carry `event`, `booking_id`, `occurrence_id` in the push data, as the booking pushes do.

## Trust
- `POST /v1/bookings/{id}/trust-mark` `{"same": true}` → 204. Either participant of the booking marks the other, from 1 hour before departure to 24 hours after. `same:false` writes no mark. One mark per pair, valid 1 year; marking again renews it. Outside the hours: 409 `not_now`. The end is 24 hours after the latest departure.
- `GET /v1/me/trust` → `{"checks": 2, "needed": 3, "verified": false, "checked_by": [{"name": "Άννα", "at": "2026-12-11T…"}], "ratings_count": 14, "rides_kept": 19, "rides_total": 20}`
  `rides_kept` counts completed rides. `rides_total` adds the ones the caller broke: cancelled by them less than 24 hours before departure, or a no-show. A driver's departure counts once.

## Plate lookup
- `GET /v1/vehicles/plate/{plate}` → `{"make","model","engine_cc","colour","first_year","insured": true|false|null,"kteo_until": "2027-06-15"|null}`; 404 `plate_not_found`; 503 `lookup_unavailable`. Fuel is not in the registry, the app asks. Behind one Go interface: mock by default (refuses production without an explicit flag), real opencar.data.gov.gr client behind config, 1 request/second, answers cached 24 hours in `plate_lookups` (no VIN, no mileage). Every key may be `null` except `make`. 400 `invalid_request` for a text that is not a plate; 10 lookups a minute per person (429). Real client: `OPENCAR_URL`. `TODO(real-service)` and a section in `docs/REAL_SERVICES.md`.

## Point photo
- `GET /v1/places/points` items add `"photo_url": "…"|null`.
- `PUT /v1/places/points/photo?point={id}` raw JPEG/PNG (same limits and re-encoding as `/v1/me/photo`), only by somebody with a booking or route at that point → 204. First photo wins until a moderator removes it; a later upload is 204 and ignored. «Booking or route at that point»: a confirmed or completed booking (either side) with pickup or drop-off within 200 m, or an active route of the caller starting or ending within 200 m; else 403 `forbidden`. 404 unknown point. `photo_url` is `GET /v1/places/points/photo?point=…&v=…` (auth). Moderator: `DELETE /v1/moderation/places/points/photo?point=…` → 204.

## Client only (no server)
`net` (existing alternatives after a cancellation), `offline` (trip cached on the phone, erased when it expires), chat quick replies.
