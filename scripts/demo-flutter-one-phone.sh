#!/usr/bin/env bash
# Build and serve the Flutter Android demo for one phone.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

IP=${IP:-$(hostname -I | awk '{print $1}')}
TS=${TS:-$(tailscale ip -4 2>/dev/null | head -1 || true)}
API_PORT=${API_PORT:-8082}
DOWNLOAD_PORT=${DOWNLOAD_PORT:-8101}
DB=${DB:-lan}
API_HOST=${API_HOST:-${TS:-$IP}}
OUT=${OUT:-/tmp/carpool-flutter-demo}

[[ -n "$API_HOST" ]] || { echo 'No network address found.' >&2; exit 1; }
mkdir -p "$OUT"

printf '\n\033[1mCarpool Flutter demo\033[0m\n'
printf 'Starting the backend and demo data...\n'
IP="$IP" API_PORT="$API_PORT" WEB_PORT=8100 DB="$DB" scripts/dev-lan.sh
API="http://$IP:$API_PORT/v1" DB="$DB" scripts/seed-demo.sh >/tmp/carpool-flutter-seed.log

printf 'Building the Flutter Android app...\n'
(cd app_flutter && flutter build apk --debug \
  --dart-define="API_URL=http://$API_HOST:$API_PORT" \
  --build-name=0.1.0 --build-number=1 >/tmp/carpool-flutter-build.log 2>&1)
cp app_flutter/build/app/outputs/flutter-apk/app-debug.apk "$OUT/carpool-flutter-demo.apk"
pkill -f "serve-web.py $OUT $DOWNLOAD_PORT" 2>/dev/null || true
( setsid python3 scripts/serve-web.py "$OUT" "$DOWNLOAD_PORT" >/tmp/carpool-flutter-download.log 2>&1 </dev/null & )
sleep 2

cat <<TXT

\033[1mInstall Flutter on one Android phone\033[0m
  http://$API_HOST:$DOWNLOAD_PORT/carpool-flutter-demo.apk

After download, tap the APK and install it. Then open Carpool.

Try this scenario:
  1. Sign in as Νίκος: +306900000103
  2. Ask for Αλεξανδρούπολη → Κομοτηνή
  3. Switch to Γιώργος: +306900000101
  4. Accept the ride, then switch back to Νίκος

The sign-in code fills itself in. The APK is Flutter and already points to
this demo server. Stop everything with: scripts/stop-demo.sh
TXT
