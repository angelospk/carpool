# Carpool Flutter

The Carpool app (`gr.carpool.app.flutter`). It talks to the Go API in this
repository. The Expo app it replaced is at the git tag `expo-final`
([../docs/CUTOVER.md](../docs/CUTOVER.md)).

```bash
flutter pub get
flutter analyze
flutter test
./tool/e2e.sh                 # all scenarios on an Android emulator
E2E_SMOKE=1 ./tool/e2e.sh     # the PR smoke subset
E2E_VIDEO=1 ./tool/e2e.sh integration_test/trip_chat_test.dart
```

## End-to-end tests

`integration_test/` runs the whole app on an Android emulator
(`tool/e2e.sh`), its HTTP answered by the fake backend in
`integration_test/backends.dart`; `harness.dart` provides `net.on(...)`,
`net.offline`, `net.missing`, recorded date/time fixtures around Europe/Athens
and the wait/scroll helpers. The same rule as the other apps applies: a change
to UI or behaviour adds or extends a scenario, `tool/e2e.sh` passes, and the new
test fails without the change. One scenario per file; each file is its own
launch. Films go to `build/e2e-video/<scenario>_test.mp4`.

The manual two-Android-phone checklist is [../docs/TEST-CHECKLIST.md](../docs/TEST-CHECKLIST.md).
The full PR gate is listed in [../README.md](../README.md#gate-for-every-flutter-pr).
