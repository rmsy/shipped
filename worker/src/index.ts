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
 *   POST   /github/webhook        — HMAC-verified; counts pushes, writes the
 *                                    7-day log and pushes to devices
 *
 * Every route but the webhook requires a Firebase App Check token.
 *
 * A daily cron (wrangler.toml) prunes the 7-day log.
 */

import { Hono } from "hono";

import { accounts } from "./accounts";
import { devices } from "./devices";
import type { Env } from "./env";
import { github } from "./github";
import { log, pruneLog } from "./log";
import { handleExchange, handleRefresh } from "./oauth";
import { requireAppCheck } from "./app-check";
import { unixNow } from "./devices";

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

app.route("/github", github);

// The daily cron ------------------------------------------------------------

/** Deletes the log rows that fell out of the 7-day window. */
async function scheduled(
  _controller: ScheduledController,
  env: Env,
): Promise<void> {
  const deleted = await pruneLog(env.DB, unixNow());
  console.log(`log: pruned ${deleted} rows`);
}

// The Hono app, with the cron's handler beside its fetch handler.
export default Object.assign(app, { scheduled });
