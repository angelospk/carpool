import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

const secret = "test-secret";
const t3 = "https://t3.example/webhook";

async function signature(body) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const bytes = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body)));
  return `sha256=${[...bytes].map((x) => x.toString(16).padStart(2, "0")).join("")}`;
}

function env(overrides = {}) {
  return { CARPOOL_MONITOR_WEBHOOK_SECRET: secret, T3_WEBHOOK_URL: t3, ...overrides };
}

test("rejects missing or invalid signatures", async () => {
  const body = JSON.stringify({ source: "carpool-monitor", event: "alert", timestamp: new Date().toISOString() });
  let response = await worker.fetch(new Request("https://bridge.test", { method: "POST", body }), env());
  assert.equal(response.status, 401);
  response = await worker.fetch(new Request("https://bridge.test", { method: "POST", body, headers: { "x-carpool-signature": "sha256=bad" } }), env());
  assert.equal(response.status, 401);
});

test("forwards a valid event to T3", async () => {
  const body = JSON.stringify({ source: "carpool-monitor", event: "alert", timestamp: new Date().toISOString(), metrics: { ram_percent: 81 } });
  const calls = [];
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init) => { calls.push({ url, init }); return new Response("ok", { status: 202 }); };
  try {
    const response = await worker.fetch(new Request("https://bridge.test", { method: "POST", body, headers: { "x-carpool-signature": await signature(body) } }), env());
    assert.equal(response.status, 202);
    assert.equal(calls[0].url, t3);
    assert.equal(calls[0].init.body, body);
  } finally { globalThis.fetch = original; }
});

test("rejects stale and invalid events", async () => {
  const body = JSON.stringify({ source: "other", event: "alert", timestamp: new Date(Date.now() - 600_000).toISOString() });
  const response = await worker.fetch(new Request("https://bridge.test", { method: "POST", body, headers: { "x-carpool-signature": await signature(body) } }), env());
  assert.equal(response.status, 422);
});
