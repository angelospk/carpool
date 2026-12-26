const MAX_BODY_BYTES = 64 * 1024;
const MAX_CLOCK_SKEW_SECONDS = 5 * 60;

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

function timingSafeEqual(a, b) {
  if (a.length !== b.length) return false;
  let result = 0;
  for (let i = 0; i < a.length; i += 1) result |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return result === 0;
}

function bytesToHex(bytes) {
  return [...new Uint8Array(bytes)].map((value) => value.toString(16).padStart(2, "0")).join("");
}

async function sign(secret, body) {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return bytesToHex(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body)));
}

async function digest(body) {
  return bytesToHex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(body)));
}

async function handle(request, env) {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (!env.CARPOOL_MONITOR_WEBHOOK_SECRET || !env.T3_WEBHOOK_URL) {
    return json({ error: "bridge_not_configured" }, 503);
  }

  const length = Number(request.headers.get("content-length") || 0);
  if (length > MAX_BODY_BYTES) return json({ error: "body_too_large" }, 413);
  const body = await request.text();
  if (new TextEncoder().encode(body).byteLength > MAX_BODY_BYTES) return json({ error: "body_too_large" }, 413);

  const supplied = request.headers.get("x-carpool-signature") || "";
  const expected = `sha256=${await sign(env.CARPOOL_MONITOR_WEBHOOK_SECRET, body)}`;
  if (!timingSafeEqual(supplied, expected)) return json({ error: "invalid_signature" }, 401);

  let payload;
  try { payload = JSON.parse(body); } catch { return json({ error: "invalid_json" }, 400); }
  if (payload?.source !== "carpool-monitor" || !["alert", "recovery"].includes(payload?.event)) {
    return json({ error: "invalid_event" }, 422);
  }
  const timestamp = Date.parse(payload.timestamp);
  if (!Number.isFinite(timestamp) || Math.abs(Date.now() - timestamp) > MAX_CLOCK_SKEW_SECONDS * 1000) {
    return json({ error: "stale_event" }, 401);
  }

  const replayKey = `replay:${await digest(body)}`;
  if (env.REPLAY_KV) {
    if (await env.REPLAY_KV.get(replayKey)) return json({ accepted: true, duplicate: true }, 202);
  }

  const upstream = await fetch(env.T3_WEBHOOK_URL, {
    method: "POST",
    headers: { "content-type": "application/json", "user-agent": "carpool-alert-bridge/1" },
    body,
  });
  if (!upstream.ok) return json({ error: "t3_webhook_failed" }, 502);
  if (env.REPLAY_KV) await env.REPLAY_KV.put(replayKey, "1", { expirationTtl: MAX_CLOCK_SKEW_SECONDS * 2 });
  return json({ accepted: true }, 202);
}

export default { fetch: handle };
