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
 *   GET    /health                — the running version, newest migration and
 *                                    minimum app version
 *
 * Every route but the webhook and /health requires a Firebase App Check token.
 *
 * Every answer to the app names the minimum supported app version once there
 * is one (app-version.ts).
 *
 * A daily cron (wrangler.toml) prunes the 7-day log and raises that minimum.
 */

import { Hono } from "hono";
import { except } from "hono/combine";

import { accounts } from "./accounts";
import { appVersions, raiseMinimum } from "./app-version";
import { devices } from "./devices";
import type { Env } from "./env";
import { contractError, unixNow } from "./errors";
import { github } from "./github";
import { health } from "./health";
import { log, pruneLog } from "./log";
import { handleExchange, handleRefresh } from "./oauth";
import { requireAppCheck, type AppCheckEnv } from "./app-check";

const app = new Hono<AppCheckEnv>();

// Everything but what answers GitHub and a deploy's check answers the app.
app.use("*", except(["/github/*", "/health"], appVersions()));

// The OAuth routes must carry a valid Firebase App Check JWT (`/accounts`,
// `/device` and `/log` check their own). The GitHub webhook is HMAC-signed by
// GitHub itself and intentionally excluded, and `/health` tells a deploy's
// check only what is running.
app.use("/oauth/*", requireAppCheck);

// JSON error + 404 handlers -------------------------------------------------

app.notFound((c) => contractError(c, "notFound", "route"));

app.onError((err, c) => {
  console.error("unhandled", err);
  return contractError(c, "internal");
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

// GET /health ---------------------------------------------------------------

app.route("/health", health);

// The daily cron ------------------------------------------------------------

/** Deletes the log rows that fell out of the 7-day window, and raises the
 *  minimum app version when the oldest one in use has moved on. */
async function scheduled(
  _controller: ScheduledController,
  env: Env,
): Promise<void> {
  const now = unixNow();
  const deleted = await pruneLog(env.DB, now);
  console.log(`log: pruned ${deleted} rows`);
  await raiseMinimum(env.DB, now);
}

// The Hono app, with the cron's handler beside its fetch handler.
export default Object.assign(app, { scheduled });
