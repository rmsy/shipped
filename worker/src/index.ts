/**
 * Shipped Worker entrypoint. Routes:
 *
 *   POST   /accounts/connect      — link a GitHub account; returns a link key
 *   POST   /accounts/:id/refresh  — update its username, installations, emails
 *   DELETE /accounts/:id          — remove it, its keys, links and log rows
 *   POST   /device/register       — link a device to accounts by link key
 *   DELETE /device/:pushToken     — remove a device and its links
 *   PUT    /device/state          — the device's push mode and goal state
 *   GET    /log                   — the accounts' last 7 days of commits
 *   POST   /oauth/exchange        — GitHub OAuth code → tokens (adds the secret)
 *   POST   /oauth/refresh         — GitHub OAuth token refresh
 *   POST   /github/webhook        — HMAC-verified; acked, nothing sent yet
 *
 * Every route but the webhook requires a Firebase App Check token.
 *
 * v1's schema (#89) replaced 0.1's `devices` table, so 0.1's webhook fan-out
 * is gone: counting and sending pushes come back in #91.
 */

import { Hono } from "hono";

import { accounts } from "./accounts";
import { devices } from "./devices";
import type { Env } from "./env";
import { verifyWebhookSignature } from "./github";
import { log } from "./log";
import { handleExchange, handleRefresh } from "./oauth";
import { requireAppCheck } from "./app-check";

interface HonoEnv {
  Bindings: Env;
  Variables: { appCheckAppId: string };
}

const app = new Hono<HonoEnv>();

// The OAuth routes must carry a valid Firebase App Check JWT (`/accounts`,
// `/device` and `/log` check their own, answering in the contract's error
// body). The GitHub
// webhook is HMAC-signed by GitHub itself and intentionally excluded.
app.use("/oauth/*", requireAppCheck);

// JSON error + 404 handlers -------------------------------------------------

app.notFound((c) => c.json({ error: "not_found" }, 404));

app.onError((err, c) => {
  console.error("unhandled", err);
  return c.json({ error: "internal_error" }, 500);
});

// /accounts/* --------------------------------------------------------------

app.route("/accounts", accounts);

// /device/*, /log ------------------------------------------------------------

app.route("/device", devices);
app.route("/log", log);

// POST /oauth/exchange, POST /oauth/refresh --------------------------------

app.post("/oauth/exchange", handleExchange);
app.post("/oauth/refresh", handleRefresh);

// POST /github/webhook ------------------------------------------------------

app.post("/github/webhook", async (c) => {
  const raw = await c.req.text();
  const sig = c.req.header("x-hub-signature-256");
  const valid = await verifyWebhookSignature(
    raw,
    sig ?? null,
    c.env.GITHUB_WEBHOOK_SECRET,
  );
  if (!valid) {
    return c.json({ error: "bad_signature" }, 401);
  }

  const eventName = c.req.header("x-github-event");
  const deliveryId = c.req.header("x-github-delivery");
  if (!eventName || !deliveryId) {
    return c.json({ error: "missing_headers" }, 400);
  }

  // GitHub sends `ping` on initial install — ack it but do nothing.
  if (eventName === "ping") {
    return c.json({ ok: true, ping: true });
  }

  // Counting the event and sending pushes comes back in #91.
  return c.json({ ok: true });
});

export default app;
