#!/usr/bin/env bash
# The core journeys A1..A7 against a real API and a real PostgreSQL + PostGIS,
# driven through the app's own Dart client. No emulator, no map data (routing is
# answered by scripts/journeys/osrmstub).
#
#   CARPOOL_TEST_DSN=postgres://…/carpool scripts/journeys.sh [flutter test args]
#   scripts/journeys.sh --name A4
#
# Makes a database of its own next to the one in the DSN and drops it at the
# end. SQL runs through $JOURNEY_PSQL (default: psql, or psql inside the
# container $JOURNEY_PG_CONTAINER when there is no local psql).
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if [ -d "$HOME/flutter/bin" ]; then export PATH="$HOME/flutter/bin:$PATH"; fi
dsn=${CARPOOL_TEST_DSN:?set CARPOOL_TEST_DSN}
db="carpool_journeys_$$"
api_port=${JOURNEY_API_PORT:-18099}
osrm_port=${JOURNEY_OSRM_PORT:-18098}

# postgres://user:pw@host:port/name?query
url_no_query=${dsn%%\?*}
query=""; [[ $dsn == *\?* ]] && query="?${dsn#*\?}"
db_dsn="${url_no_query%/*}/$db$query"
user=${dsn#*://}; user=${user%%[:@]*}

if [ -z "${JOURNEY_PSQL:-}" ]; then
  if command -v psql >/dev/null; then
    psql_cmd() { psql "${url_no_query%/*}/$1$query" -v ON_ERROR_STOP=1 -qtA; }
  else
    container=${JOURNEY_PG_CONTAINER:-carpool-v2-pg}
    psql_cmd() { docker exec -i "$container" psql -U "$user" -d "$1" -v ON_ERROR_STOP=1 -qtA; }
  fi
else
  psql_cmd() { $JOURNEY_PSQL -d "$1" -v ON_ERROR_STOP=1 -qtA; }
fi
export -f psql_cmd

work=$(mktemp -d)
api_pid="" osrm_pid=""
cleanup() {
  status=$?
  [ -n "$api_pid" ] && kill "$api_pid" 2>/dev/null && wait "$api_pid" 2>/dev/null || true
  [ -n "$osrm_pid" ] && kill "$osrm_pid" 2>/dev/null && wait "$osrm_pid" 2>/dev/null || true
  echo "DROP DATABASE IF EXISTS $db WITH (FORCE)" | psql_cmd postgres >/dev/null || true
  if [ "$status" != 0 ] && [ -f "$work/api.log" ]; then
    echo "--- api errors ---" >&2
    grep -E '"level":"(ERROR|WARN)"' "$work/api.log" | tail -20 >&2 || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

SECONDS=0
cd "$root"
go build -o "$work/" ./cmd/api ./cmd/guest-stop ./scripts/journeys/osrmstub
echo "CREATE DATABASE $db" | psql_cmd postgres

export DATABASE_URL="$db_dsn"
export JWT_SECRET="journeys-journeys-journeys-journeys"
export DEV_MODE=true
export ALLOW_MOCK_SERVICES=true
export PUBLIC_BASE_URL="http://127.0.0.1:$api_port"
"$work/osrmstub" -addr "127.0.0.1:$osrm_port" & osrm_pid=$!
HTTP_ADDR="127.0.0.1:$api_port" OSRM_URL="http://127.0.0.1:$osrm_port" \
  REGION_FIXTURE="$root/fixtures/regions/greece.geojson" \
  "$work/api" >"$work/api.log" 2>&1 & api_pid=$!
ready=""
for _ in $(seq 1 120); do
  kill -0 "$api_pid" 2>/dev/null || break
  if curl -fsS "http://127.0.0.1:$api_port/v1/readyz" >/dev/null 2>&1; then ready=1; break; fi
  sleep 0.5
done
if [ -z "$ready" ]; then
  echo "journeys: the API did not come up" >&2
  tail -20 "$work/api.log" >&2
  exit 1
fi
"$work/guest-stop" -slug ktel -label "Αλεξανδρούπολη, ΚΤΕΛ" -lat 40.8457 -lon 25.8739 >/dev/null 2>&1

# The journeys change the clock of a departure and read what only the database
# knows, through this one script.
declare -f psql_cmd >"$work/sql.sh"
{ [ -z "${JOURNEY_PSQL:-}" ] || echo "JOURNEY_PSQL='$JOURNEY_PSQL'"
  echo "container='${container:-}' user='$user' url_no_query='$url_no_query' query='$query'"
  echo 'set -euo pipefail'
  echo "psql_cmd $db"; } >>"$work/sql.sh"

cd "$root/app_flutter"
JOURNEY_API="http://127.0.0.1:$api_port" JOURNEY_SQL="$work/sql.sh" \
  flutter test test_journeys --concurrency=1 --reporter expanded "$@"
echo "journeys: ${SECONDS}s"
