# The Oracle VM

`carpool.haroldpoi.dev` runs on the Oracle Cloud VM (E2.1.Micro: 1 GB RAM, 2
vCPU, x86_64), next to Vaultwarden. SSH as `ubuntu` goes through the MacBook
(`ssh oracle-vm`); the public port 22 only lets CI's `deploy` user in.

```
Cloudflare tunnel ──> Caddy 127.0.0.1:8180 ──> /get        APK in /opt/carpool/apk
                                           └─> everything  API 127.0.0.1:8187
                                                            ├─ PostGIS (volume carpool_pgdata)
                                                            └─ OSRM (/opt/carpool/osrm-data)
```

## How a change gets there

- **API**: a push to master that touches Go code runs `deploy-api`. CI builds
  the image (the VM cannot: a Go build does not fit in 1 GB), pipes
  `docker save` over SSH, and `carpool-deploy` loads it, restarts the API and
  waits for `/v1/readyz`. Not ready within 90 s means the previous image goes
  back. Migrations run at boot, so a deploy cannot roll back a schema: keep
  migrations additive.
- **APK**: a push that touches `app/` runs `build-apk`, which publishes a release
  APK signed with our own key and `versionCode` = the run number.
  `https://carpool.haroldpoi.dev/get` serves the newest.

## What lives where

| What | Where |
|---|---|
| Stack | `/opt/carpool/compose.yml` (this directory's `compose.yml`) |
| Secrets | `/opt/carpool/.env`, root-only. A copy is on the mini PC in `~/.config/carpool/vps.env` |
| Running image | `/opt/carpool/tag.env` |
| Deploy script | `/usr/local/bin/carpool-deploy`, run via the forced-command key in `/home/deploy/.ssh/authorized_keys` |
| Backup script | `/usr/local/bin/carpool-backup`, the second key in the same file |
| Caddy | `/etc/caddy/Caddyfile` (this directory's `Caddyfile`) |
| Tunnel | `/etc/cloudflared/config.yml`, ingress `carpool.haroldpoi.dev` → `http://127.0.0.1:8180` |
| APK signing key | GitHub secrets, and `~/.config/carpool/release.keystore` on the mini PC. Lose it and installed apps can no longer be updated. |

## Firewall

The VM's public IP is in this repo (`pull-backup.sh`), so the origin must not
serve anything Cloudflare does not front. Every site on the VM (carpool, vault,
push, hub, dsn, symvouli) arrives through the cloudflared tunnel, which dials
out; nothing listens publicly on 80/443, and Caddy binds to loopback.

So no inbound web port is open at all, not even to Cloudflare's ranges (a
tunnel never needs them, so there is no range list to refresh). Since
2026-10-13 `/etc/iptables/rules.v4` (loaded at boot by `netfilter-persistent`)
accepts only established traffic, ICMP, loopback and port 22; everything else
gets `REJECT`. The previous file is `/etc/iptables/rules.v4.bak-20261013`.

Check from outside: `curl -m 8 http://92.5.41.191/` must fail to connect.
A new public site goes through the tunnel (`/etc/cloudflared/config.yml`), never
through a new INPUT rule.

## Backups

Nightly at 03:30 the mini PC pulls a `pg_dump` into `~/backups/carpool/` and
keeps the last 30 (`carpool-backup.timer`, a systemd user timer running
`pull-backup.sh`). It uses its own key, `~/.config/carpool/vps_backup`, forced
to `carpool-backup`: CI's deploy key cannot read the data, and this key cannot
ship code. Restore with `pg_restore -d <db> <file>`.

## Pilot monitor and thread webhook

`scripts/carpool-monitor.py` runs on the host, outside Docker. It checks RAM,
CPU, disk use, API readiness and PostgreSQL connections every minute. It can
also read a search p95 value from `CARPOOL_MONITOR_SEARCH_P95_FILE` when the
deployment writes that value. A signal must stay over its limit for 15 minutes
before an alert is sent.

Install the script and unit as root, then create `/opt/carpool/monitor.env`
from `carpool-monitor.env.example` with a long random secret:

```bash
install -o root -g root -m 0755 scripts/carpool-monitor.py /opt/carpool/scripts/
install -o root -g root -m 0644 deploy/vps/carpool-monitor.service /etc/systemd/system/
install -o root -g root -m 0600 deploy/vps/carpool-monitor.env.example /opt/carpool/monitor.env
systemctl daemon-reload
systemctl enable --now carpool-monitor.service
```

Set `CARPOOL_MONITOR_WEBHOOK_URL` to the Cloudflare Worker URL from
`workers/carpool-alert-bridge`. The Worker is the public bridge that opens the
discussion thread. Keep `CARPOOL_MONITOR_WEBHOOK_SECRET` identical on the VPS
and Worker, with mode `0600` on the VPS. The request body contains a checklist
and measurements.
The `X-Carpool-Signature` header is `sha256=` followed by an HMAC-SHA256 of the
exact request body. The receiver must verify it before creating a thread. The
monitor sends one alert for a sustained breach and one recovery event after
the signal returns to green. It never changes VPS or production by itself.

`compose.yml`, `Caddyfile`, `carpool-deploy` and `carpool-backup` are **not** synced by CI. A
change to them is copied by hand; letting CI write a compose file would let a
leaked deploy key mount anything on the host.

## By hand

```bash
ssh oracle-vm
cd /opt/carpool
C="sudo docker compose --env-file .env --env-file tag.env"
$C ps
$C logs -f api
# roll back to an earlier image
sudo docker image ls carpool-api
echo API_TAG=<sha> | sudo tee tag.env && $C up -d
```
