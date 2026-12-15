/**
 * Shipped Worker entrypoint. Routes:
 *
 *   POST   /device/register       — upsert (token, installation) rows for the
 *                                   installations the caller's token can access
 *   DELETE /device/:apns_token    — idempotent unregister
 *   POST   /oauth/exchange        — GitHub OAuth code → tokens (adds the secret)
 *   POST   /oauth/refresh         — GitHub OAuth token refresh
 *   POST   /github/webhook        — HMAC-verified relay → silent APNs pushes
 *
 * `/device/*` and `/oauth/*` require a Firebase App Check token.
 * We ack the webhook immediately and fan out pushes via `ctx.waitUntil`
 * so GitHub's 10s ack budget is never in danger.
 */

import { Hono, type Context } from "hono";
import { z } from "zod";

import type { Env } from "./env";
import {
  deleteByToken,
  deleteByTokenAndInstallation,
  findByInstallation,
  registerDevice,
} from "./devices";
import {
  extractInstallationId,
  packDescriptorsForDevices,
  verifyWebhookSignature,
} from "./github";
import {
  fetchAccessibleInstallationIds,
  fetchUserLogin,
  type GitHubFailureReason,
} from "./github-api";
import { buildSilentPushPayload, sendSilentPush } from "./apns";
import { handleExchange, handleRefresh } from "./oauth";
import { requireAppCheck } from "./app-check";

interface HonoEnv {
  Bindings: Env;
  Variables: { appCheckAppId: string };
}

const app = new Hono<HonoEnv>();

// Device-originated routes must carry a valid Firebase App Check JWT. The
// GitHub webhook is HMAC-signed by GitHub itself and intentionally excluded.
app.use("/device/*", requireAppCheck);
app.use("/oauth/*", requireAppCheck);

// JSON error + 404 handlers -------------------------------------------------

app.notFound((c) => c.json({ error: "not_found" }, 404));

app.onError((err, c) => {
  console.error("unhandled", err);
  return c.json({ error: "internal_error" }, 500);
});

// /device/register ----------------------------------------------------------

function githubFailure(c: Context<HonoEnv>, reason: GitHubFailureReason) {
  return reason === "unauthorized"
    ? c.json({ error: "github_unauthorized" }, 401)
    : c.json({ error: "github_upstream" }, 502);
}

const registerBodySchema = z.object({
  apns_token: z
    .string()
    .min(16)
    .max(256)
    .regex(/^[0-9a-fA-F]+$/, "apns_token must be hex"),
  installation_ids: z.array(z.number().int().nonnegative()).min(1).max(50),
  env: z.enum(["prod", "dev"]).default("prod"),
  bundle_id: z.string().min(1).max(128).optional(),
});

app.post("/device/register", async (c) => {
  const auth = c.req.header("authorization") ?? c.req.header("Authorization");
  if (!auth || !/^Bearer\s+/i.test(auth)) {
    return c.json({ error: "unauthorized" }, 401);
  }
  const userToken = auth.replace(/^Bearer\s+/i, "").trim();
  if (userToken.length === 0) {
    return c.json({ error: "unauthorized" }, 401);
  }

  let rawBody: unknown;
  try {
    rawBody = await c.req.json();
  } catch {
    return c.json({ error: "bad_json" }, 400);
  }
  const parsed = registerBodySchema.safeParse(rawBody);
  if (!parsed.success) {
    return c.json({ error: "bad_request", issues: parsed.error.issues }, 400);
  }

  // Resolve the caller's login and the installations their token can access.
  // The client's `installation_ids` are a request, not a fact: registering a
  // device on an installation makes it a recipient of that installation's
  // events, so only ids GitHub confirms for this user are stored.
  const [login, accessible] = await Promise.all([
    fetchUserLogin(userToken),
    fetchAccessibleInstallationIds(userToken),
  ]);
  if (!login.ok) return githubFailure(c, login.reason);
  if (!accessible.ok) return githubFailure(c, accessible.reason);
  const githubLogin = login.data;

  const installationIds = [...new Set(parsed.data.installation_ids)].filter(
    (id) => accessible.data.has(id),
  );
  if (installationIds.length === 0) {
    return c.json({ error: "installation_forbidden" }, 403);
  }

  const bundleId = parsed.data.bundle_id ?? c.env.APNS_BUNDLE_ID;
  await Promise.all(
    installationIds.map((installationId) =>
      registerDevice(c.env.DB, {
        apnsToken: parsed.data.apns_token,
        githubLogin,
        installationId,
        bundleId,
        env: parsed.data.env,
      }),
    ),
  );

  return c.json(
    {
      ok: true,
      github_login: githubLogin,
      installations: installationIds,
    },
    200,
  );
});

// POST /oauth/exchange, POST /oauth/refresh --------------------------------

app.post("/oauth/exchange", handleExchange);
app.post("/oauth/refresh", handleRefresh);

// DELETE /device/:apns_token -----------------------------------------------

app.delete("/device/:apns_token", async (c) => {
  const token = c.req.param("apns_token");
  if (!/^[0-9a-fA-F]{16,256}$/.test(token)) {
    return c.json({ error: "bad_token" }, 400);
  }
  await deleteByToken(c.env.DB, token);
  // Idempotent — always 204 regardless of whether rows existed.
  return new Response(null, { status: 204 });
});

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

  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return c.json({ error: "bad_json" }, 400);
  }

  const installationId = extractInstallationId(parsed);
  if (installationId === null) {
    return c.json({ error: "no_installation" }, 400);
  }

  // Fan out async — we want the webhook acked inside GitHub's 10s window.
  c.executionCtx.waitUntil(
    dispatchPushes({
      env: c.env,
      eventName,
      deliveryId,
      installationId,
      rawEvent: parsed,
    }),
  );

  return c.json({ ok: true });
});

// ---------------------------------------------------------------------------

interface DispatchArgs {
  readonly env: Env;
  readonly eventName: string;
  readonly deliveryId: string;
  readonly installationId: number;
  readonly rawEvent: unknown;
}

/**
 * Exported for direct-testing — the end-to-end webhook test asserts on the
 * side-effects (APNs calls, DB deletions) that happen inside here.
 */
export async function dispatchPushes(args: DispatchArgs): Promise<void> {
  const devices = await findByInstallation(args.env.DB, args.installationId);
  if (devices.length === 0) return;

  const packed = packDescriptorsForDevices({
    eventName: args.eventName,
    deliveryId: args.deliveryId,
    rawEvent: args.rawEvent,
    devices,
  });

  await Promise.all(
    packed.map(async ({ device, descriptor }) => {
      const payload = buildSilentPushPayload(
        descriptor as unknown as Record<string, unknown>,
      );
      const result = await sendSilentPush({
        deviceToken: device.apns_token,
        payload,
        collapseId: descriptor.id,
        env: args.env,
      });
      if (!result.ok && result.permanent) {
        await deleteByTokenAndInstallation(
          args.env.DB,
          device.apns_token,
          device.installation_id,
        );
      }
    }),
  );
}

export default app;
