#!/usr/bin/env bash
# Start a complete, single-phone demo.
#
# Run from the repository root:
#   scripts/demo-one-phone.sh
#
# The script starts the local services, publishes the demo routes, and prints
# one browser link. It is safe to run again. The seeded accounts keep their
# data and old demo routes are retired before new ones are published.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

IP=${IP:-$(hostname -I | awk '{print $1}')}
# Keep the one-phone demo away from the older development server, which may
# still own 8080/8099 after an interrupted run.
API_PORT=${API_PORT:-8082}
WEB_PORT=${WEB_PORT:-8100}
DB=${DB:-lan}

if [[ -z "$IP" ]]; then
  echo "Could not find this computer's network address." >&2
  echo "Run again with IP=the-computer-address scripts/demo-one-phone.sh" >&2
  exit 1
fi

printf '\n\033[1mCarpool demo\033[0m\n'
printf 'Starting the app for one phone...\n'

IP="$IP" API_PORT="$API_PORT" WEB_PORT="$WEB_PORT" DB="$DB" \
  scripts/dev-lan.sh

printf '\n\033[1mAdding the ready-made demo\033[0m\n'
API="http://$IP:$API_PORT/v1" DB="$DB" \
  scripts/seed-demo.sh

cat <<TXT

\033[1mOpen this link on your phone\033[0m
  http://$IP:$WEB_PORT

\033[1mTry this 5-minute scenario\033[0m
  1. Sign in as Νίκος with +306900000103.
  2. Ask for the Αλεξανδρούπολη → Κομοτηνή ride.
  3. Switch account to Γιώργος with +306900000101 and accept it.
  4. Switch back to Νίκος and open the trip.

The one-time code fills itself in. You do not need a second phone.
To stop the demo later, run: scripts/stop-demo.sh
TXT
