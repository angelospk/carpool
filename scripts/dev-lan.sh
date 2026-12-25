#!/usr/bin/env bash
# Bring the backend up on the LAN, so a phone can run the app against it.
#
#   scripts/dev-lan.sh
#
# Nothing here survives a reboot, not the containers and not the API, so this
# exists to be re-run rather than debugged.
#
# It is idempotent: containers are started if stopped, the API is replaced if
# already running. Accounts and routes are left
# alone; use scripts/seed-demo.sh for those.
set -euo pipefail

cd "$(dirname "$0")/.."

# The address the phone will use. Explicitly not localhost: the app has the
# API URL compiled into it.
IP=${IP:-$(hostname -I | awk '{print $1}')}
API_PORT=${API_PORT:-8080}
DB=${DB:-lan}

step() { printf '\n\033[1m%s\033[0m\n' "$*"; }

step "backing services"
docker compose -f docker-compose.dev.yml up -d
# Compose returns once the containers are started, not once Postgres is ready to
# answer, and the API exits rather than waits if it cannot connect.
for _ in $(seq 30); do
  docker compose -f docker-compose.dev.yml ps --format '{{.Health}}' | grep -qv healthy || break
  sleep 2
done
echo "   postgis + osrm healthy"

step "database $DB"
psql "postgres://carpool:carpool@localhost:5433/postgres?sslmode=disable" -tAc \
  "SELECT 1 FROM pg_database WHERE datname='$DB'" | grep -q 1 ||
  psql "postgres://carpool:carpool@localhost:5433/postgres?sslmode=disable" -c "CREATE DATABASE $DB"
echo "   ready (migrations run at API boot)"

step "api on $IP:$API_PORT"
pkill -f 'bin/api' 2>/dev/null || true
go build -o bin/api ./cmd/api
DATABASE_URL="postgres://carpool:carpool@localhost:5433/$DB?sslmode=disable" \
JWT_SECRET="lan-dev-secret-that-is-long-enough-32b" \
DEV_MODE=true HTTP_ADDR="0.0.0.0:$API_PORT" \
PUBLIC_BASE_URL="http://$IP:$API_PORT" \
REGION_FIXTURE=fixtures/regions/greece.geojson \
  setsid ./bin/api < /dev/null > /tmp/api-lan.log 2>&1 &
disown
# 60s, not 20: the first boot after a schema change runs migrations before it
# listens, and a run that gave up at 20 seconds was declared failed nine seconds
# before the API answered.
for _ in $(seq 60); do
  curl -fs -o /dev/null "http://$IP:$API_PORT/v1/regions" 2>/dev/null && break
  sleep 1
done
curl -fsS -o /dev/null "http://$IP:$API_PORT/v1/regions" ||
  { echo "the API did not come up; see /tmp/api-lan.log" >&2; exit 1; }
echo "   up, DEV_MODE, log at /tmp/api-lan.log"

# The LAN address and the Tailscale address are not interchangeable, and which
# one works depends on where the phone is. Printing both, labelled, is cheaper
# than working out afterwards why the app could not connect.
TS=$(tailscale ip -4 2>/dev/null | head -1 || true)

cat <<TXT

Build the app against this API (from app_flutter/):
$(printf 'Same wifi:  \033[1mflutter run --dart-define=API_URL=http://%s:%s\033[0m' "$IP" "$API_PORT")${TS:+
$(printf 'Tailscale:  \033[1mflutter run --dart-define=API_URL=http://%s:%s\033[0m' "$TS" "$API_PORT")}

Sign in with any seeded number — the code fills itself in, so tap through.
Type the number in full, including +30; the field starts at +30 and the
button stays dead until the whole thing is there.

  +306900000101   Γιώργος   driver
  +306900000102   Μαρία     driver
  +306900000103   Νίκος     passenger

No accounts yet? Run scripts/seed-demo.sh.
Stop everything: pkill -f bin/api; docker compose -f docker-compose.dev.yml down
TXT
