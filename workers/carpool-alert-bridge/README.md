# Carpool alert bridge

This Worker is the only public endpoint for the capacity monitor. It checks the
monitor's HMAC-SHA256 signature, accepts only recent `alert` or `recovery`
events, suppresses replayed bodies with KV, and forwards valid JSON to the T3
webhook. It never contains either secret in source control.

## Configure

1. Create a T3 scheduled task with a `webhook` trigger and `bindToCurrentThread=false`.
   Use a prompt that reads the incoming `event`, `metrics`, `body`, and
   `thread.checklist`. Keep the returned webhook URL private.
2. Create a KV namespace and replace the placeholder `id` in `wrangler.toml`.
3. Run `npx wrangler secret put CARPOOL_MONITOR_WEBHOOK_SECRET` and enter the
   same random value used by the VPS monitor.
4. Run `npx wrangler secret put T3_WEBHOOK_URL` and enter the T3 webhook URL.
5. Deploy with `npx wrangler deploy`.
6. Set the VPS `CARPOOL_MONITOR_WEBHOOK_URL` to the Worker URL. Keep the
   monitor secret in `/opt/carpool/monitor.env` with mode `0600`.

The Worker returns `202` for an accepted event and for a duplicate replay. It
returns `401` for a bad signature or stale timestamp. The T3 URL is never sent
back to the caller.
