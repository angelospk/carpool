#!/usr/bin/env bash
set -euo pipefail
pkill -f 'bin/api' 2>/dev/null || true
pkill -f 'serve-web.py' 2>/dev/null || true
pkill -f 'http.server 8099' 2>/dev/null || true
pkill -f 'http.server 8101' 2>/dev/null || true
docker compose -f "$(dirname "$0")/../docker-compose.dev.yml" down
printf 'Carpool demo stopped.\n'
