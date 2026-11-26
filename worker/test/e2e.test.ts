import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../src/index";
import { dispatchPushes } from "../src/index";
import { _resetApnsJwtCache } from "../src/apns";
import { _resetJwksCacheForTests } from "../src/app-check";
import { findByInstallation, registerDevice } from "../src/devices";
import {
  appCheckJwksHandler,
  installP8IntoEnv,
  makeTestP8,
  mockFetch,
  resetDb,
  signWebhook,
  withValidAppCheck,
  type FetchMockHandle,
} from "./helpers";
import pushPayload from "./fixtures/push.json";

// Signed and delivered as-is by the Worker; the exact bytes must match between
// signWebhook() and the request body. JSON.stringify gives us a stable string
// independent of the source file's whitespace.
const pushRaw = JSON.stringify(pushPayload);

let handle: FetchMockHandle | null = null;

beforeEach(async () => {
  await resetDb();
  _resetApnsJwtCache();
  _resetJwksCacheForTests();
  installP8IntoEnv(await makeTestP8());
});

afterEach(() => {
  handle?.restore();
  handle = null;
});

function executionCtx(): ExecutionContext & { drain: () => Promise<unknown> } {
  const waited: Promise<unknown>[] = [];
  return {
    waitUntil(p: Promise<unknown>) {
      waited.push(p);
    },
    passThroughOnException() {
      // no-op in tests
      return;
    },
    props: {},
    drain: () => Promise.all(waited),
  } as ExecutionContext & { drain: () => Promise<unknown> };
}

/**
 * GitHub mock for the register route. `/user` resolves to alice;
 * `/user/installations` lists the given ids, or returns the given response.
 */
function githubMock(
  installations: readonly number[] | (() => Response),
): (req: Request) => Response {
  const json = (body: unknown) =>
    new Response(JSON.stringify(body), {
      status: 200,
      headers: { "content-type": "application/json" },
    });
  return (req) => {
    const url = new URL(req.url);
    if (url.hostname === "api.github.com" && url.pathname === "/user") {
      return json({ login: "alice", id: 1 });
    }
    if (
      url.hostname === "api.github.com" &&
      url.pathname === "/user/installations"
    ) {
      return typeof installations === "function"
        ? installations()
        : json({
            total_count: installations.length,
            installations: installations.map((id) => ({ id })),
          });
    }
    return new Response("unexpected", { status: 500 });
  };
}

async function register(installationIds: readonly number[]): Promise<Response> {
  return app.request(
    "http://worker.test/device/register",
    await withValidAppCheck({
      method: "POST",
      headers: {
        authorization: "Bearer gho_testtoken",
        "content-type": "application/json",
      },
      body: JSON.stringify({
        apns_token: "a1".repeat(32),
        installation_ids: installationIds,
        env: "prod",
      }),
    }),
    env,
  );
}

describe("POST /device/register", () => {
  it("creates rows from a valid GitHub user token", async () => {
    handle = mockFetch(appCheckJwksHandler(githubMock([7, 8])));

    const res = await register([7, 8]);

    expect(res.status).toBe(200);
    const body = await res.json<{
      github_login: string;
      installations: number[];
    }>();
    expect(body.github_login).toBe("alice");
    expect(body.installations).toEqual([7, 8]);
    expect(await findByInstallation(env.DB, 7)).toHaveLength(1);
    expect(await findByInstallation(env.DB, 8)).toHaveLength(1);
  });

  it("asks GitHub for the caller's installations with the caller's token", async () => {
    handle = mockFetch(appCheckJwksHandler(githubMock([7])));

    await register([7]);

    const call = handle.calls.find((c) =>
      c.url.startsWith("https://api.github.com/user/installations"),
    );
    expect(call?.headers.authorization).toBe("Bearer gho_testtoken");
  });

  it("registers only the installations the caller can access", async () => {
    handle = mockFetch(appCheckJwksHandler(githubMock([7])));

    const res = await register([7, 9]);

    expect(res.status).toBe(200);
    const body = await res.json<{ installations: number[] }>();
    expect(body.installations).toEqual([7]);
    expect(await findByInstallation(env.DB, 7)).toHaveLength(1);
    expect(await findByInstallation(env.DB, 9)).toHaveLength(0);
  });

  it("registers a repeated installation id once", async () => {
    handle = mockFetch(appCheckJwksHandler(githubMock([7])));

    const res = await register([7, 7]);

    expect(res.status).toBe(200);
    const body = await res.json<{ installations: number[] }>();
    expect(body.installations).toEqual([7]);
  });

  it("returns 403 and stores nothing when no requested installation is accessible", async () => {
    handle = mockFetch(appCheckJwksHandler(githubMock([7])));

    const res = await register([9]);

    expect(res.status).toBe(403);
    expect(await res.json()).toEqual({ error: "installation_forbidden" });
    expect(await findByInstallation(env.DB, 9)).toHaveLength(0);
  });

  it("returns 401 and stores nothing when GitHub rejects the installations lookup", async () => {
    handle = mockFetch(
      appCheckJwksHandler(
        githubMock(() => new Response("forbidden", { status: 403 })),
      ),
    );

    const res = await register([7]);

    expect(res.status).toBe(401);
    expect(await findByInstallation(env.DB, 7)).toHaveLength(0);
  });

  it.each([
    ["an error status", () => new Response("boom", { status: 500 })],
    [
      "an unexpected body shape",
      () => new Response(JSON.stringify({ nope: true }), { status: 200 }),
    ],
    ["a non-JSON body", () => new Response("<html>", { status: 200 })],
    [
      "a primary rate limit",
      () =>
        new Response("rate limited", {
          status: 403,
          headers: { "x-ratelimit-remaining": "0" },
        }),
    ],
    [
      "a secondary rate limit",
      () =>
        new Response("slow down", {
          status: 403,
          headers: { "retry-after": "60" },
        }),
    ],
    [
      "a network failure",
      () => {
        throw new TypeError("network down");
      },
    ],
  ])(
    "returns 502 and stores nothing when the installations lookup hits %s",
    async (_label, installations) => {
      handle = mockFetch(appCheckJwksHandler(githubMock(installations)));

      const res = await register([7]);

      expect(res.status).toBe(502);
      expect(await findByInstallation(env.DB, 7)).toHaveLength(0);
    },
  );

  it("returns 401 when GitHub rejects the token", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unauth", { status: 401 })),
    );
    const res = await app.request(
      "http://worker.test/device/register",
      await withValidAppCheck({
        method: "POST",
        headers: {
          authorization: "Bearer gho_bad",
          "content-type": "application/json",
        },
        body: JSON.stringify({
          apns_token: "a1".repeat(32),
          installation_ids: [7],
        }),
      }),
      env,
    );
    expect(res.status).toBe(401);
  });

  it("returns 401 without auth header", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const res = await app.request(
      "http://worker.test/device/register",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          apns_token: "a1".repeat(32),
          installation_ids: [7],
        }),
      }),
      env,
    );
    expect(res.status).toBe(401);
  });

  it("returns 400 on malformed body", async () => {
    handle = mockFetch(
      appCheckJwksHandler(
        () => new Response(JSON.stringify({ login: "alice" }), { status: 200 }),
      ),
    );
    const res = await app.request(
      "http://worker.test/device/register",
      await withValidAppCheck({
        method: "POST",
        headers: {
          authorization: "Bearer gho_testtoken",
          "content-type": "application/json",
        },
        body: JSON.stringify({ apns_token: "nothex", installation_ids: [] }),
      }),
      env,
    );
    expect(res.status).toBe(400);
  });
});

describe("DELETE /device/:apns_token", () => {
  it("wipes rows when the token exists", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const token = "c3".repeat(32);
    await registerDevice(env.DB, {
      apnsToken: token,
      githubLogin: "alice",
      installationId: 1,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    const res = await app.request(
      `http://worker.test/device/${token}`,
      await withValidAppCheck({ method: "DELETE" }),
      env,
    );
    expect(res.status).toBe(204);
    expect(await findByInstallation(env.DB, 1)).toHaveLength(0);
  });

  it("is idempotent for unknown tokens", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const res = await app.request(
      `http://worker.test/device/${"d4".repeat(32)}`,
      await withValidAppCheck({ method: "DELETE" }),
      env,
    );
    expect(res.status).toBe(204);
  });

  it("rejects non-hex tokens with 400", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const res = await app.request(
      "http://worker.test/device/not-a-hex-token",
      await withValidAppCheck({ method: "DELETE" }),
      env,
    );
    expect(res.status).toBe(400);
  });
});

describe("POST /github/webhook end-to-end", () => {
  const secret = env.GITHUB_WEBHOOK_SECRET;

  it("fans out one push per device whose login authored commits", async () => {
    const aliceToken = "aa".repeat(32);
    const bobToken = "bb".repeat(32);
    const zoeToken = "cc".repeat(32);
    await registerDevice(env.DB, {
      apnsToken: aliceToken,
      githubLogin: "alice",
      installationId: 42,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    await registerDevice(env.DB, {
      apnsToken: bobToken,
      githubLogin: "bob",
      installationId: 42,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    await registerDevice(env.DB, {
      apnsToken: zoeToken,
      githubLogin: "zoe",
      installationId: 42,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });

    handle = mockFetch((req) => {
      if (req.url.includes("apns.test.invalid")) {
        return new Response("", { status: 200 });
      }
      return new Response("unexpected", { status: 500 });
    });

    const ctx = executionCtx();
    const sig = await signWebhook(pushRaw, secret);
    const res = await app.request(
      "http://worker.test/github/webhook",
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-github-event": "push",
          "x-github-delivery": "delivery-uuid-1",
          "x-hub-signature-256": sig,
        },
        body: pushRaw,
      },
      env,
      ctx,
    );
    expect(res.status).toBe(200);

    // Drain the waitUntil promise before asserting side-effects.
    await ctx.drain();

    const currentHandle = handle;
    expect(currentHandle).toBeDefined();
    if (!currentHandle) return;

    const sentTo = currentHandle.calls
      .filter((c) => c.url.includes("apns.test.invalid"))
      .map((c) => c.url);
    expect(sentTo).toHaveLength(2);
    expect(sentTo.some((u) => u.endsWith(`/3/device/${aliceToken}`))).toBe(
      true,
    );
    expect(sentTo.some((u) => u.endsWith(`/3/device/${bobToken}`))).toBe(true);
    expect(sentTo.some((u) => u.endsWith(`/3/device/${zoeToken}`))).toBe(false);

    const aliceCall = currentHandle.calls.find((c) =>
      c.url.endsWith(`/3/device/${aliceToken}`),
    );
    expect(aliceCall).toBeDefined();
    if (!aliceCall) return;
    expect(aliceCall.headers["apns-push-type"]).toBe("background");
    expect(aliceCall.headers["apns-priority"]).toBe("5");
    expect(aliceCall.headers["apns-topic"]).toBe("me.isaacmoore.shipped");
    expect(aliceCall.headers["apns-collapse-id"]).toBe("delivery-uuid-1");
    const body = JSON.parse(aliceCall.body ?? "{}");
    expect(body.aps["content-available"]).toBe(1);
    expect(body.ev.kind).toBe("push");
    expect(body.ev.delta).toBe(2);
    expect(body.ev.id).toBe("delivery-uuid-1");
    expect(body.ev.repo).toBe("acme/shipped");
  });

  it("deletes a device row on APNs 410 Unregistered", async () => {
    const deadToken = "de".repeat(32);
    await registerDevice(env.DB, {
      apnsToken: deadToken,
      githubLogin: "alice",
      installationId: 42,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });

    handle = mockFetch(
      () =>
        new Response(JSON.stringify({ reason: "Unregistered" }), {
          status: 410,
        }),
    );

    await dispatchPushes({
      env,
      eventName: "push",
      deliveryId: "d",
      installationId: 42,
      rawEvent: JSON.parse(pushRaw),
    });

    expect(await findByInstallation(env.DB, 42)).toHaveLength(0);
  });

  it("rejects a bad signature with 401", async () => {
    const res = await app.request(
      "http://worker.test/github/webhook",
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-github-event": "push",
          "x-github-delivery": "d",
          "x-hub-signature-256": "sha256=deadbeef",
        },
        body: pushRaw,
      },
      env,
      executionCtx(),
    );
    expect(res.status).toBe(401);
  });

  it("returns 400 when required GitHub headers are missing", async () => {
    const sig = await signWebhook(pushRaw, secret);
    const res = await app.request(
      "http://worker.test/github/webhook",
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-hub-signature-256": sig,
        },
        body: pushRaw,
      },
      env,
      executionCtx(),
    );
    expect(res.status).toBe(400);
  });

  it("acks ping events without processing", async () => {
    const body = JSON.stringify({
      zen: "Anything added dilutes everything else.",
    });
    const sig = await signWebhook(body, secret);
    const res = await app.request(
      "http://worker.test/github/webhook",
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-github-event": "ping",
          "x-github-delivery": "ping-1",
          "x-hub-signature-256": sig,
        },
        body,
      },
      env,
      executionCtx(),
    );
    expect(res.status).toBe(200);
  });
});

describe("POST /oauth/exchange", () => {
  const githubTokenURL = "https://github.com/login/oauth/access_token";

  it("forwards code + code_verifier + client_secret to GitHub and proxies the token response", async () => {
    handle = mockFetch(
      appCheckJwksHandler((req) => {
        if (req.url !== githubTokenURL) {
          return new Response("unexpected url " + req.url, { status: 500 });
        }
        return new Response(
          JSON.stringify({
            access_token: "gho_mock_access",
            refresh_token: "ghr_mock_refresh",
            expires_in: 28800,
            refresh_token_expires_in: 15724800,
            token_type: "bearer",
          }),
          { status: 200, headers: { "content-type": "application/json" } },
        );
      }),
    );

    const res = await app.request(
      "http://worker.test/oauth/exchange",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          code: "abc123code",
          code_verifier: "v".repeat(64),
          redirect_uri: "shipped://oauth-callback",
        }),
      }),
      env,
    );

    expect(res.status).toBe(200);
    const body = await res.json<{
      access_token: string;
      refresh_token: string;
    }>();
    expect(body.access_token).toBe("gho_mock_access");
    expect(body.refresh_token).toBe("ghr_mock_refresh");

    const call = handle?.calls.find((c) => c.url === githubTokenURL);
    expect(call).toBeDefined();
    if (!call) return;
    expect(call.method).toBe("POST");
    expect(call.headers["content-type"]).toBe(
      "application/x-www-form-urlencoded",
    );
    expect(call.headers.accept).toBe("application/json");
    const params = new URLSearchParams(call.body ?? "");
    expect(params.get("client_id")).toBe(env.GITHUB_CLIENT_ID);
    expect(params.get("client_secret")).toBe(env.GITHUB_CLIENT_SECRET);
    expect(params.get("grant_type")).toBe("authorization_code");
    expect(params.get("code")).toBe("abc123code");
    expect(params.get("code_verifier")).toBe("v".repeat(64));
    expect(params.get("redirect_uri")).toBe("shipped://oauth-callback");
  });

  it("proxies GitHub OAuth error bodies back to the device", async () => {
    handle = mockFetch(
      appCheckJwksHandler(
        () =>
          new Response(
            JSON.stringify({
              error: "bad_verification_code",
              error_description: "The code passed is incorrect or expired.",
            }),
            { status: 200, headers: { "content-type": "application/json" } },
          ),
      ),
    );

    const res = await app.request(
      "http://worker.test/oauth/exchange",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          code: "stale",
          code_verifier: "v".repeat(64),
          redirect_uri: "shipped://oauth-callback",
        }),
      }),
      env,
    );
    expect(res.status).toBe(200);
    const body = await res.json<{ error: string; error_description: string }>();
    expect(body.error).toBe("bad_verification_code");
    expect(body.error_description).toContain("expired");
  });

  it("rejects bodies missing required fields with 400", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const res = await app.request(
      "http://worker.test/oauth/exchange",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ code: "only-code" }),
      }),
      env,
    );
    expect(res.status).toBe(400);
  });

  it("rejects a too-short code_verifier with 400", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const res = await app.request(
      "http://worker.test/oauth/exchange",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          code: "abc",
          code_verifier: "too-short",
          redirect_uri: "shipped://oauth-callback",
        }),
      }),
      env,
    );
    expect(res.status).toBe(400);
  });

  it("returns 502 if GitHub is unreachable", async () => {
    handle = mockFetch(
      appCheckJwksHandler((req) => {
        // JWKS endpoint is handled by appCheckJwksHandler above;
        // anything else (i.e. the GitHub token URL) should fail the network.
        if (req.url === githubTokenURL) {
          throw new TypeError("network down");
        }
        return new Response("unexpected", { status: 500 });
      }),
    );
    const res = await app.request(
      "http://worker.test/oauth/exchange",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          code: "abc",
          code_verifier: "v".repeat(64),
          redirect_uri: "shipped://oauth-callback",
        }),
      }),
      env,
    );
    expect(res.status).toBe(502);
  });
});

describe("POST /oauth/refresh", () => {
  const githubTokenURL = "https://github.com/login/oauth/access_token";

  it("forwards refresh_token + client_secret with grant_type=refresh_token", async () => {
    handle = mockFetch(
      appCheckJwksHandler(
        () =>
          new Response(
            JSON.stringify({
              access_token: "gho_rotated",
              refresh_token: "ghr_rotated",
              expires_in: 28800,
              refresh_token_expires_in: 15724800,
              token_type: "bearer",
            }),
            { status: 200, headers: { "content-type": "application/json" } },
          ),
      ),
    );

    const res = await app.request(
      "http://worker.test/oauth/refresh",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ refresh_token: "ghr_old" }),
      }),
      env,
    );

    expect(res.status).toBe(200);
    const body = await res.json<{ access_token: string }>();
    expect(body.access_token).toBe("gho_rotated");

    const call = handle?.calls.find((c) => c.url === githubTokenURL);
    expect(call).toBeDefined();
    if (!call) return;
    const params = new URLSearchParams(call.body ?? "");
    expect(params.get("client_id")).toBe(env.GITHUB_CLIENT_ID);
    expect(params.get("client_secret")).toBe(env.GITHUB_CLIENT_SECRET);
    expect(params.get("grant_type")).toBe("refresh_token");
    expect(params.get("refresh_token")).toBe("ghr_old");
    // Refresh must not carry code_verifier — PKCE only binds the initial code.
    expect(params.get("code_verifier")).toBeNull();
  });

  it("rejects missing refresh_token with 400", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const res = await app.request(
      "http://worker.test/oauth/refresh",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({}),
      }),
      env,
    );
    expect(res.status).toBe(400);
  });
});

describe("404", () => {
  it("returns JSON 404 for unknown routes", async () => {
    const res = await app.request("http://worker.test/nope", undefined, env);
    expect(res.status).toBe(404);
    const body = await res.json<{ error: string }>();
    expect(body.error).toBe("not_found");
  });
});
