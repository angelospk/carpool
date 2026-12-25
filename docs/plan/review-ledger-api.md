# Review ledger: CodeRabbit findings, Go server

- api-1: declined — stricter shape check in a test helper (extra test hardening).
- api-2: fixed — an own-car estimate is dated by its own fuel price.
- api-3: fixed — an own-car estimate no longer needs the other fuel's price.
- api-4: fixed — the guest form names the reporting exception to "deleted tomorrow".
- api-5: disagreed — Caddy overwrites X-Real-IP (deploy/Caddyfile:21, deploy/vps/Caddyfile:30) and the API is loopback-only (internal/api/ratelimit.go:63-67).
- api-6: disagreed — outbox.id is bigserial (00001_init.sql:374) and the test enqueues sequentially, so ORDER BY id is enqueue order.
- api-7: disagreed — women_only_nb is the holder's own filter for later bookings; tightening it, like turning women_only on, never voided a booking. Only a gender change is checked.
- api-8: fixed — the gender check runs in the update's transaction, under the user and trip locks that Accept takes.
- api-9: disagreed — checkJourney already maps ErrOutsideGreece to 400 outside_country, else 500 (internal/api/search_handlers.go:112-121).
- api-10: fixed — a repeated request stores the newly picked car for the next ask; a pending ask stands (no new error code for old clients).
- api-11: disagreed — an omitted visibility keeps the stored one (internal/store/routes.go:320,329).
- api-12: declined — the fixture has two cars and the test passes without skipping (extra test hardening).
- api-13: disagreed — settle runs inside ConfirmTrip's transaction, so a failure rolls the confirmation back (internal/store/trips.go, ConfirmTrip).
- api-14: disagreed — GetTrip requires a participant and clears payment fields unless the viewer is a passenger with a booking (internal/store/trips.go, GetTrip).
- api-15: disagreed — chi serves the path directly; TestOldWebAppAddressesRedirect passes for /app//evil.example, GET and HEAD.
