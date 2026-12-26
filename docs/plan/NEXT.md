# Simplification: where it stands (2026-12-24)

Merged into `master` at `66e04e7` and deployed to production. `deploy-api`
run [51453180811](https://github.com/angelospk/carpool/actions/runs/51453180811)
is green end to end (vet, tests, image, ship, public smoke test) and
`https://carpool.haroldpoi.dev/v1/readyz` answers `ready`. PR #13 is merged.
Plan: `docs/plan/2026-12-simplify.md`. Design: `docs/plan/mockups-v2.html`.

## Done
- Phase 1 (steps 1.1–1.9) — `69781a0`. Codex: Go APPROVE; Flutter round-2 findings fixed by hand. CodeRabbit: 1 finding, refuted (SDK ^3.13.7).
- Phase 2 server (2.1, 2.2, 2.8) — `e85b810`. UI foundation (2.4, 2.5) — `a64f5e0`. Screens (2.3, 2.6–2.9) — commit after `9715c81`.
- Phase 4a: weekend plans, standing arrangements, reverse driver offers removed (−5.661 lines) — `9715c81`.
- Item 4: `scripts/qa-adversarial.sh` cleanup — `2b6b726`.
- Item 5: staticcheck SA4006 cleanup — `2b6b726`.
- Item 6: all five API contract gaps and Flutter wiring — `2b6b726`.
- Review fixes for phase 2 + 4a (`90fbaa2`, `3f47fc0`), iOS Swift Package Manager build files (`13b00b1`), and the timezone-safe home/trip pickup comparison (`66e04e7`).

## Gate results (2026-12-24)
- `make check` (vet, staticcheck, full test suite): green.
- `make test-race`: green.
- `make test-routed` against the real Greece OSRM extract: 5/5 green.
- `scripts/e2e.sh` against a local API + PostGIS + OSRM: passed, 0 booking-invariant violations.
- `flutter analyze`: no issues. `flutter test`: 276 passed, 12 skipped.
- `flutter build apk --release` (CI run [51451423341](https://github.com/angelospk/carpool/actions/runs/51451423341)): green, signed and verified. Artifact `carpool-flutter-12.apk`, built from `3f47fc0` (same app code as `66e04e7`; the last commit only touches a Go test).
- Production deploy of `66e04e7`: green.
- Migration diff since `5cb66e3`: only new `00048_query_optimizations.sql`; no historical migration edited.
- `git diff --check 5cb66e3` reports trailing whitespace only in `docs/plan/2026-12-simplify.md` (Markdown hard breaks) and the OFL font license text.

## Line count (same method as the plan §12)

| Area | `5cb66e3` | `66e04e7` |
|---|---:|---:|
| Go | 29.907 | 29.059 |
| Expo | 17.089 | 17.094 |
| Flutter | 7.934 | 15.023 |
| SQL | 2.426 | 2.436 |
| **Total** | **57.356** | **63.612** |

Expo is still present (Phase 4c not done), and Flutter grew with the new
screens, so the total is higher until 4b/4c remove code. The `< 37.841` target
applies after the full Expo withdrawal.

## Open
0. **Pilot capacity and expansion:** follow [the pilot capacity plan](pilot-capacity-and-expansion.md). Use a separate 2 vCPU / 4 GB VPS for the prototype and pilot. Keep the current 1 GB Oracle VM out of the pilot path.
1. **Polish / strategy order (Helium, 2026-12-23):** stop new features and iOS work; the binding constraint is distribution, not code.
   - Talk to one institution (ΠΓΝ Αλεξανδρούπολης or ΔΠΘ) for one destination and one shift; ask how many iPhones there are.
   - Run a manual ride experiment and measure the funnel from Caddy logs.
   - Send the six insurance questions in `docs/research/04-passenger-insurance.md` to the lawyer.
   - Play internal testing ($25); install `carpool-flutter-12.apk` on a real Android phone and do the two-phone QA.
2. Emulator evidence videos from Gate 2 (`phase2-driver`, `phase2-passenger`, `phase2-network`, `phase2-completion`) are not recorded yet. Human 2-second comprehension test also not done.
3. iOS CI (`flutter-ios`) fails; deferred until iPhone measurements show the pilot needs it.
4. Phase 4b: remove live drive / positions / WebSocket (`internal/drives`, `internal/live`, `internal/ws`, their handlers and routes, `app_flutter/lib/platform/drive_tracker.dart`, «Φεύγω τώρα» in trip_screen), after Android pilot testing.
5. Phase 4c: delete Expo (`app/`), Expo web from `Dockerfile` and `deploy-api.yml`, `build-apk.yml`, after Android pilot testing. Keep the Go-rendered share pages (`internal/api/web.go`, shared route pages).
6. `docs/plan/2026-12-simplify.md` §12 report table still has dashes; fill from the table above if the plan file is kept as the record.

## Test setup
```bash
docker run -d --name carpool-simplify-pg -e POSTGRES_USER=carpool -e POSTGRES_PASSWORD=carpool \
  -e POSTGRES_DB=carpool -p 127.0.0.1:55439:5432 --tmpfs /var/lib/postgresql/data postgis/postgis:16-3.4
export PATH="$HOME/flutter/bin:$PATH"
export GOFLAGS=-buildvcs=false CARPOOL_TEST_DSN='postgres://carpool:carpool@127.0.0.1:55439/carpool?sslmode=disable'
go test ./... -count=1        # full suite ~15 min on this machine
make test-race                # ~5 min under the race detector
cd app_flutter && flutter analyze && flutter test
```
For routed tests start OSRM (`docker run ... -v .../osrm-data:/data`), then
`CARPOOL_TEST_OSRM=http://127.0.0.1:5000 make test-routed`. For `scripts/e2e.sh`,
create a separate `smoke` database and run the API with `DEV_MODE=true`,
`REGION_FIXTURE=fixtures/regions/greece.geojson`, and `API=http://127.0.0.1:8099/v1`.
