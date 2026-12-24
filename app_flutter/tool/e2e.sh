#!/usr/bin/env bash
# End-to-end tests of the Flutter app (integration_test/*_test.dart): the
# whole app on an Android emulator, its HTTP answered by the fake backend in
# integration_test/backends.dart.
#
#   tool/e2e.sh                                  every scenario
#   tool/e2e.sh integration_test/trip_chat_test.dart   one file
#   E2E_SMOKE=1 tool/e2e.sh                      the PR smoke subset
#   E2E_VIDEO=1 tool/e2e.sh [files]              also film each file:
#                                                build/e2e-video/<file>.mp4
#
# With no emulator up it boots the AVD $E2E_AVD (default qa36) without a
# window, and shuts that one down at the end, also when the tests fail. An
# emulator that is already up (the CI emulator-runner) stays up.
set -euo pipefail
cd "$(dirname "$0")/.."

SDK=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Android/Sdk}}
ADB=$SDK/platform-tools/adb
AVD=${E2E_AVD:-qa36}
if [ -d "$HOME/flutter/bin" ]; then export PATH="$HOME/flutter/bin:$PATH"; fi

device() { "$ADB" devices | awk '/^emulator-[0-9]+\tdevice$/ {print $1; exit}'; }
serial=$(device)
booted=""
cleanup() {
  if [ -n "$booted" ] && [ -n "$serial" ]; then
    "$ADB" -s "$serial" emu kill >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT
if [ -z "$serial" ]; then
  echo "e2e: booting $AVD"
  "$SDK/emulator/emulator" -avd "$AVD" -no-window -no-audio -no-boot-anim -no-snapshot-save -gpu swiftshader_indirect \
    >/tmp/e2e-emulator.log 2>&1 &
  booted=1
  "$ADB" wait-for-device
  serial=$(device)
  for _ in $(seq 1 120); do
    [ "$("$ADB" -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
    sleep 2
  done
  sleep 20 # a fresh boot keeps the CPU busy for a while; a test then may not finish its tear-down in time
fi

targets=("$@")
if [ ${#targets[@]} -eq 0 ] && [ "${E2E_SMOKE:-}" = 1 ]; then
  targets=(
    integration_test/auth_otp_test.dart
    integration_test/driver_vehicle_publish_test.dart
    integration_test/passenger_request_match_test.dart
    integration_test/trip_chat_test.dart
    integration_test/deep_link_route_and_trip_share_test.dart
  )
fi
if [ "${E2E_VIDEO:-}" != 1 ]; then
  [ ${#targets[@]} -eq 0 ] && targets=(integration_test)
  flutter test "${targets[@]}" -d "$serial"
  exit
fi

# Films: one screen recording per file (each file is its own launch of the app),
# held on the end screen.
[ ${#targets[@]} -eq 0 ] && targets=(integration_test/*_test.dart)
mkdir -p build/e2e-video
status=0
for f in "${targets[@]}"; do
  name=$(basename "$f" .dart)
  "$ADB" -s "$serial" shell rm -f /data/local/tmp/e2e.mp4
  rec=""
  # The recording starts with the test on the device, not with the build and the install before it.
  while IFS= read -r line; do
    if [[ $line == "e2e-exit "* ]]; then [ "${line#e2e-exit }" = 0 ] || status=1; continue; fi
    echo "$line"
    if [ -z "$rec" ] && [[ $line =~ ^[0-9]+:[0-9]+\ \+0:\  ]] && [[ $line != *loading* ]]; then
      "$ADB" -s "$serial" shell screenrecord --size 540x1200 --bit-rate 4000000 /data/local/tmp/e2e.mp4 </dev/null &
      rec=$!
    fi
  done < <(flutter test "$f" -d "$serial" --dart-define=E2E_VIDEO=true 2>&1 && rc=0 || rc=$?; echo; echo "e2e-exit $rc")
  "$ADB" -s "$serial" shell pkill -INT screenrecord || true
  [ -n "$rec" ] && wait "$rec" 2>/dev/null || true
  sleep 1
  "$ADB" -s "$serial" pull /data/local/tmp/e2e.mp4 "build/e2e-video/$name.mp4" >/dev/null && echo "$PWD/build/e2e-video/$name.mp4"
done
exit $status
