# Simplification: where it stopped (2026-12-12)

Branch `feat/simplify-2026-12` (pushed). Not merged: `master` deploys to production.
Plan: `docs/plan/2026-12-simplify.md`. Design: `docs/plan/mockups-v2.html`.

## Done
- Phase 1 (steps 1.1–1.9) — `69781a0`. Codex: Go APPROVE; Flutter round-2 findings fixed by hand. CodeRabbit: 1 finding, refuted (SDK ^3.13.7).
- Phase 2 server (2.1, 2.2, 2.8) — `e85b810`. UI foundation (2.4, 2.5) — `a64f5e0`. Screens (2.3, 2.6–2.9) — commit after `9715c81`.
- Phase 4a: weekend plans, standing arrangements, reverse driver offers removed (−5.661 lines) — `9715c81`.

## Open
1. Codex review of phase 2 + 4a: job `c398f0e1cdfe4885acdfd61d2108b58c`
   (`python3 ~/agent-bridge/agent_client.py check <id>`). Fix critical/important findings.
2. Phase 4b: remove live drive / positions / WebSocket (`internal/drives`, `internal/live`, `internal/ws`,
   their handlers and routes, `app_flutter/lib/platform/drive_tracker.dart`, «Φεύγω τώρα» in trip_screen).
3. Phase 4c: delete Expo (`app/`), Expo web from `Dockerfile` and `deploy-api.yml`, `build-apk.yml`.
   Keep the Go-rendered share pages (`internal/api/web.go`, shared route pages).
4. `scripts/qa-adversarial.sh` lines ~510–527 still call `/repeat` and `/arrangements`.
5. Staticcheck SA4006 in `internal/api/live_test.go:104` (goes away with 4b).
6. API gaps the screens need (each a small server field):
   - `recent_routes` in `/v1/home` for «Συχνές διαδρομές / Ξανά» on home.
   - driver name + departure in `GET /v1/requests/{id}` (waiting screen says «Ρωτήσαμε έναν οδηγό»).
   - origin/destination coordinates in the request status (so «Ψάξε ξανά» keeps the places).
   - pickup point + per-ask pickup time in `GET /v1/asks/{id}` (detour pin on the driver's ask screen).
   - `confirmed_by_me` in `GET /v1/trips/past`.
7. Phase gates not yet run: emulator videos (driver, passenger, network, completion), `make test-race`,
   `make test-routed`, `scripts/e2e.sh` with the invariants SQL, line count before/after.
8. Merge to `master` only after 1–7, then check the deploy.

## Test setup
```bash
docker run -d --name carpool-simplify-pg -e POSTGRES_USER=carpool -e POSTGRES_PASSWORD=carpool \
  -e POSTGRES_DB=carpool -p 127.0.0.1:55439:5432 --tmpfs /var/lib/postgresql/data postgis/postgis:16-3.4
export GOFLAGS=-buildvcs=false CARPOOL_TEST_DSN='postgres://carpool:carpool@127.0.0.1:55439/carpool?sslmode=disable'
go test ./... -count=1        # full suite ~15 min on this machine
cd app_flutter && flutter analyze && flutter test
```
