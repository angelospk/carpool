#!/usr/bin/env bash
# End-to-end tests of the Flutter app (integration_test/*_test.dart): the
# whole app on an Android emulator, its HTTP answered by the fake backend in
# integration_test/backends.dart.
#
#   tool/e2e.sh                                  every scenario
#   tool/e2e.sh integration_test/trip_chat_test.dart   one file
#   E2E_SMOKE=1 tool/e2e.sh                      a quick local subset
#   E2E_SHARD=1/3 tool/e2e.sh                    the first of 3 groups (CI)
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
emulator_pid=""
cleanup() {
  if [ -n "$booted" ]; then
    if [ -n "$serial" ]; then
      "$ADB" -s "$serial" emu kill >/dev/null 2>&1 || true
    fi
    if [ -n "$emulator_pid" ] && kill -0 "$emulator_pid" 2>/dev/null; then
      kill "$emulator_pid" >/dev/null 2>&1 || true
    fi
  fi
}
trap cleanup EXIT
if [ -z "$serial" ]; then
  echo "e2e: booting $AVD"
  "$SDK/emulator/emulator" -avd "$AVD" -no-window -noaudio -no-boot-anim -no-snapshot-save -gpu swiftshader_indirect \
    >/tmp/e2e-emulator.log 2>&1 &
  emulator_pid=$!
  booted=1
  # Wait for an *emulator* serial; a connected phone must not satisfy this.
  for _ in $(seq 1 60); do
    serial=$(device)
    [ -n "$serial" ] && break
    kill -0 "$emulator_pid" 2>/dev/null || {
      echo "e2e: emulator exited before adb; see /tmp/e2e-emulator.log" >&2
      exit 1
    }
    sleep 2
  done
  if [ -z "$serial" ]; then
    echo "e2e: emulator never appeared in adb; see /tmp/e2e-emulator.log" >&2
    exit 1
  fi
  booted_ok=0
  for _ in $(seq 1 150); do
    if [ "$("$ADB" -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then
      booted_ok=1
      break
    fi
    kill -0 "$emulator_pid" 2>/dev/null || break
    sleep 2
  done
  if [ "$booted_ok" != 1 ]; then
    echo "e2e: emulator did not finish booting; see /tmp/e2e-emulator.log" >&2
    exit 1
  fi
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
if [ ${#targets[@]} -eq 0 ] && [ -n "${E2E_SHARD:-}" ]; then
  if ! [[ $E2E_SHARD =~ ^([1-9])/([1-9])$ ]] || ((BASH_REMATCH[1] > BASH_REMATCH[2])); then
    echo "e2e: E2E_SHARD must look like 1/3, got '$E2E_SHARD'" >&2
    exit 2
  fi
  shard=${BASH_REMATCH[1]}
  shards=${BASH_REMATCH[2]}
  files=(integration_test/*_test.dart)
  # Every file lands in exactly one group, so a new scenario needs no list.
  for ((i = shard - 1; i < ${#files[@]}; i += shards)); do targets+=("${files[i]}"); done
  if [ ${#targets[@]} -eq 0 ]; then
    echo "e2e: no files in group $E2E_SHARD" >&2
    exit 2
  fi
  printf 'e2e: group %s: %s\n' "$E2E_SHARD" "${targets[*]}"
fi
[ ${#targets[@]} -eq 0 ] && targets=(integration_test/*_test.dart)
if [ "${E2E_VIDEO:-}" != 1 ]; then
  # Flutter has reported a test as passed when the device died under it. So each
  # file runs alone, and passes only if the device still answers afterwards.
  run_file() {
    flutter test "$1" -d "$serial" --reporter expanded && "$ADB" -s "$serial" shell true
  }
  log=$(mktemp)
  failed=()
  for f in "${targets[@]}"; do
    run_file "$f" 2>&1 | tee "$log" && continue
    # The emulator's adbd sometimes drops the connection while the app starts,
    # so no test ran. Only that gets a second try, never a test that failed.
    if grep -q 'Failed to start Dart Development Service' "$log"; then
      echo "e2e: lost the connection before $f started; trying once more"
      for _ in $(seq 1 30); do [ -n "$(device)" ] && break; sleep 2; done
      run_file "$f" && continue
    fi
    if grep -qE 'Service connection disposed|device .*offline|no devices/emulators found|emulator.*(disconnect|closed|crash)' "$log" || [ -z "$(device)" ]; then
      echo "e2e: infrastructure failure: $f" >&2
    else
      echo "e2e: application failure: $f" >&2
    fi
    failed+=("$f")
  done
  rm -f "$log"
  if [ ${#failed[@]} -gt 0 ]; then
    echo "e2e: failed: ${failed[*]}" >&2
    exit 1
  fi
  exit
fi

# Films: one screen recording per file (each file is its own launch of the app),
# held on the end screen.
mkdir -p build/e2e-video
status=0
for f in "${targets[@]}"; do
  name=$(basename "$f" .dart)
  out="build/e2e-video/$name.mp4"
  rm -f "$out"
  "$ADB" -s "$serial" shell rm -f /data/local/tmp/e2e.mp4 /data/local/tmp/e2e.pid
  recorded=0
  rc=1
  # The recording starts with the test on the device, not with the build and the install before it.
  while IFS= read -r line; do
    if [[ $line == "e2e-exit "* ]]; then rc="${line#e2e-exit }"; continue; fi
    echo "$line"
    if [ "$recorded" = 0 ] && [[ $line =~ ^[0-9]+:[0-9]+\ \+0:\  ]] && [[ $line != *loading* ]]; then
      recorded=1
      "$ADB" -s "$serial" shell \
        'screenrecord --size 540x1200 --bit-rate 4000000 /data/local/tmp/e2e.mp4 >/dev/null 2>&1 & echo $! > /data/local/tmp/e2e.pid' \
        >/dev/null
    fi
  done < <(flutter test "$f" -d "$serial" --reporter expanded --dart-define=E2E_VIDEO=true 2>&1 && rc=0 || rc=$?; echo; echo "e2e-exit $rc")
  if [ "$recorded" = 1 ]; then
    pid=$("$ADB" -s "$serial" shell cat /data/local/tmp/e2e.pid 2>/dev/null | tr -d '\r' || true)
    if [ -n "$pid" ]; then
      "$ADB" -s "$serial" shell kill -INT "$pid" >/dev/null 2>&1 || \
        "$ADB" -s "$serial" shell kill -2 "$pid" >/dev/null 2>&1 || true
    fi
    sleep 1
  fi
  if [ "$recorded" = 1 ] && "$ADB" -s "$serial" pull /data/local/tmp/e2e.mp4 "$out" >/dev/null 2>&1 && [ -s "$out" ]; then
    echo "$PWD/$out"
  else
    echo "e2e: no video recorded for $f" >&2
    status=1
  fi
  [ "$rc" = 0 ] || status=1
done
exit $status
