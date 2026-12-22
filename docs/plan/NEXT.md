# Simplification: where it stopped (2026-12-12)

Branch `feat/simplify-2026-12` (pushed). Not merged: `master` deploys to production.
Plan: `docs/plan/2026-12-simplify.md`. Design: `docs/plan/mockups-v2.html`.

## Done
- Phase 1 (steps 1.1–1.9) — `69781a0`. Codex: Go APPROVE; Flutter round-2 findings fixed by hand. CodeRabbit: 1 finding, refuted (SDK ^3.13.7).
- Phase 2 server (2.1, 2.2, 2.8) — `e85b810`. UI foundation (2.4, 2.5) — `a64f5e0`. Screens (2.3, 2.6–2.9) — commit after `9715c81`.
- Phase 4a: weekend plans, standing arrangements, reverse driver offers removed (−5.661 lines) — `9715c81`.
- Item 4: `scripts/qa-adversarial.sh` cleanup — `2b6b726`.
- Item 5: staticcheck SA4006 cleanup — `2b6b726`.
- Item 6: all five API contract gaps and Flutter wiring — `2b6b726`.

## Gate 0 decisions

- Keep live drive (Phase 4b) and Expo (Phase 4c) until after Android pilot testing.
- Upgrade secondary screens in parallel.

## Open
1. Codex review of phase 2 + 4a: job `c398f0e1cdfe4885acdfd61d2108b58c`
   (`python3 ~/agent-bridge/agent_client.py check <id>`). Fix critical/important findings.
2. Phase 4b: remove live drive / positions / WebSocket (`internal/drives`, `internal/live`, `internal/ws`,
   their handlers and routes, `app_flutter/lib/platform/drive_tracker.dart`, «Φεύγω τώρα» in trip_screen),
   after Android pilot testing.
3. Phase 4c: delete Expo (`app/`), Expo web from `Dockerfile` and `deploy-api.yml`, `build-apk.yml`,
   after Android pilot testing. Keep the Go-rendered share pages (`internal/api/web.go`, shared route pages).
4. Phase gates not yet run: emulator videos (driver, passenger, network, completion), `make test-race`,
   `make test-routed`, `scripts/e2e.sh` with the invariants SQL, line count before/after.
5. Merge to `master` only after 1–4, then check the deploy.

## Test setup
```bash
docker run -d --name carpool-simplify-pg -e POSTGRES_USER=carpool -e POSTGRES_PASSWORD=carpool \
  -e POSTGRES_DB=carpool -p 127.0.0.1:55439:5432 --tmpfs /var/lib/postgresql/data postgis/postgis:16-3.4
export GOFLAGS=-buildvcs=false CARPOOL_TEST_DSN='postgres://carpool:carpool@127.0.0.1:55439/carpool?sslmode=disable'
go test ./... -count=1        # full suite ~15 min on this machine
cd app_flutter && flutter analyze && flutter test
```
