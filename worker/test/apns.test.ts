import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { env } from "cloudflare:test";

import {
  _resetApnsJwtCache,
  buildSilentPushPayload,
  getApnsJwt,
  pemToPkcs8Bytes,
  sendSilentPush,
} from "../src/apns";
import {
  installP8IntoEnv,
  makeTestP8,
  mockFetch,
  type FetchMockHandle,
} from "./helpers";

function decodeBase64Url(s: string): Uint8Array {
  const pad = 4 - (s.length % 4);
  const padded = pad < 4 ? s + "=".repeat(pad) : s;
  const bin = atob(padded.replace(/-/g, "+").replace(/_/g, "/"));
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i += 1) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeJwt(jwt: string): {
  header: Record<string, unknown>;
  claims: Record<string, unknown>;
  signingInput: string;
  sigBytes: Uint8Array;
} {
  const parts = jwt.split(".");
  expect(parts).toHaveLength(3);
  const [h, c, s] = parts as [string, string, string];
  const header = JSON.parse(
    new TextDecoder().decode(decodeBase64Url(h)),
  ) as Record<string, unknown>;
  const claims = JSON.parse(
    new TextDecoder().decode(decodeBase64Url(c)),
  ) as Record<string, unknown>;
  return {
    header,
    claims,
    signingInput: `${h}.${c}`,
    sigBytes: decodeBase64Url(s),
  };
}

describe("pemToPkcs8Bytes", () => {
  it("handles literal \\n and normalizes whitespace", async () => {
    const pem = await makeTestP8();
    const viaReal = pemToPkcs8Bytes(pem);
    const escaped = pem.replace(/\n/g, "\\n");
    const viaEscaped = pemToPkcs8Bytes(escaped);
    expect(viaReal).toEqual(viaEscaped);
    expect(viaReal.byteLength).toBeGreaterThan(0);
  });
});

describe("getApnsJwt", () => {
  beforeEach(async () => {
    _resetApnsJwtCache();
    installP8IntoEnv(await makeTestP8());
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it("produces a JWT whose header+claims match spec", async () => {
    const before = Math.floor(Date.now() / 1000);
    const token = await getApnsJwt(env);
    const after = Math.floor(Date.now() / 1000);
    const { header, claims, sigBytes } = decodeJwt(token);
    expect(header.alg).toBe("ES256");
    expect(header.kid).toBe(env.APNS_KEY_ID);
    expect(claims.iss).toBe(env.APNS_TEAM_ID);
    expect(typeof claims.iat).toBe("number");
    expect(claims.iat).toBeGreaterThanOrEqual(before - 1);
    expect(claims.iat).toBeLessThanOrEqual(after + 1);
    // ES256 signature is raw r||s, 64 bytes.
    expect(sigBytes.byteLength).toBe(64);
  });

  it("caches the token across calls within the TTL", async () => {
    const t1 = await getApnsJwt(env);
    const t2 = await getApnsJwt(env);
    expect(t1).toBe(t2);
  });

  it("regenerates after TTL expiry", async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-04-17T00:00:00Z"));
    const t1 = await getApnsJwt(env);
    // 51 minutes later — older than the 50-minute cache window.
    vi.setSystemTime(new Date("2026-04-17T00:51:00Z"));
    const t2 = await getApnsJwt(env);
    expect(t1).not.toBe(t2);
  });
});

describe("sendSilentPush", () => {
  let handle: FetchMockHandle | null = null;

  beforeEach(async () => {
    _resetApnsJwtCache();
    installP8IntoEnv(await makeTestP8());
  });

  afterEach(() => {
    handle?.restore();
    handle = null;
  });

  it("POSTs the payload with the right headers on success", async () => {
    handle = mockFetch(() => new Response("", { status: 200 }));
    const result = await sendSilentPush({
      deviceToken: "abcd",
      payload: buildSilentPushPayload({ id: "x", kind: "push" }),
      collapseId: "x",
      env,
    });
    expect(result.ok).toBe(true);
    expect(result.permanent).toBe(false);
    const call = handle?.calls[0];
    expect(call).toBeDefined();
    if (!call) return;
    expect(call.url).toBe("https://apns.test.invalid/3/device/abcd");
    expect(call.headers["apns-push-type"]).toBe("background");
    expect(call.headers["apns-priority"]).toBe("5");
    expect(call.headers["apns-topic"]).toBe("me.isaacmoore.shipped");
    expect(call.headers["apns-collapse-id"]).toBe("x");
    expect(call.headers.authorization?.startsWith("bearer ")).toBe(true);
    const body = JSON.parse(call.body ?? "{}");
    expect(body.aps["content-available"]).toBe(1);
    expect(body.ev.id).toBe("x");
  });

  it("treats 410 as permanent", async () => {
    handle = mockFetch(
      () =>
        new Response(JSON.stringify({ reason: "Unregistered" }), {
          status: 410,
        }),
    );
    const r = await sendSilentPush({
      deviceToken: "abcd",
      payload: buildSilentPushPayload({}),
      collapseId: "x",
      env,
    });
    expect(r.ok).toBe(false);
    expect(r.permanent).toBe(true);
    expect(r.reason).toBe("Unregistered");
  });

  it("treats BadDeviceToken as permanent", async () => {
    handle = mockFetch(
      () =>
        new Response(JSON.stringify({ reason: "BadDeviceToken" }), {
          status: 400,
        }),
    );
    const r = await sendSilentPush({
      deviceToken: "abcd",
      payload: buildSilentPushPayload({}),
      collapseId: "x",
      env,
    });
    expect(r.permanent).toBe(true);
  });

  it("treats 5xx as transient (not permanent)", async () => {
    handle = mockFetch(() => new Response("upstream down", { status: 503 }));
    const r = await sendSilentPush({
      deviceToken: "abcd",
      payload: buildSilentPushPayload({}),
      collapseId: "x",
      env,
    });
    expect(r.ok).toBe(false);
    expect(r.permanent).toBe(false);
  });
});
