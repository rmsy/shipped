import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { env } from "cloudflare:test";

import {
  APNS_HOSTS,
  _resetApnsJwtCache,
  buildSilentPushPayload,
  getApnsJwt,
  pemToPkcs8Bytes,
  pushToDevice,
  sendSilentPush,
  type PushTarget,
} from "../src/apns";
import type { PushEnvironment, PushPayload } from "../src/contract";
import { unixNow } from "../src/errors";
import {
  installP8IntoEnv,
  makeTestP8,
  mockFetch,
  resetDb,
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
    vi.restoreAllMocks();
  });

  it("produces a JWT whose header+claims match spec", async () => {
    const before = unixNow();
    const token = await getApnsJwt(env);
    const after = unixNow();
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

  it("signs once for ten concurrent calls on an empty cache", async () => {
    const sign = vi.spyOn(crypto.subtle, "sign");
    const tokens = await Promise.all(
      Array.from({ length: 10 }, () => getApnsJwt(env)),
    );
    expect(sign).toHaveBeenCalledTimes(1);
    expect(new Set(tokens).size).toBe(1);
    // The shared mint is cached too: a later call signs nothing, and gets
    // a promise of its own rather than the one the burst shared.
    const first = getApnsJwt(env);
    expect(first).not.toBe(getApnsJwt(env));
    expect(await first).toBe(tokens[0]);
    expect(sign).toHaveBeenCalledTimes(1);
  });

  it("does not keep a failed mint", async () => {
    const good = env.APNS_AUTH_KEY_P8;
    installP8IntoEnv("-----BEGIN PRIVATE KEY-----\nnot a key\n");
    const failures = await Promise.allSettled(
      Array.from({ length: 3 }, () => getApnsJwt(env)),
    );
    expect(failures.map((r) => r.status)).toEqual([
      "rejected",
      "rejected",
      "rejected",
    ]);

    installP8IntoEnv(good);
    const sign = vi.spyOn(crypto.subtle, "sign");
    const token = await getApnsJwt(env);
    expect(decodeJwt(token).header.kid).toBe(env.APNS_KEY_ID);
    expect(sign).toHaveBeenCalledTimes(1);
  });

  it("mints again for a new key while an old key's mint is pending", async () => {
    const keyId = env.APNS_KEY_ID;
    const setKeyId = (id: string) => {
      (env as unknown as { APNS_KEY_ID: string }).APNS_KEY_ID = id;
    };
    try {
      const oldKey = getApnsJwt(env);
      setKeyId("NEWKEY1234");
      const newKey = getApnsJwt(env);
      expect(decodeJwt(await oldKey).header.kid).toBe(keyId);
      expect(decodeJwt(await newKey).header.kid).toBe("NEWKEY1234");
      // The old key's mint, superseded, was not cached over the new one.
      expect(await getApnsJwt(env)).toBe(await newKey);
    } finally {
      setKeyId(keyId);
    }
  });
});

const PAYLOAD: PushPayload = { v: 1, commits: [], more: true };
const NOTIFICATION = buildSilentPushPayload(PAYLOAD);

/** Apple's answer for one host: a status and, when it fails, a reason. */
interface Answer {
  readonly status: number;
  readonly reason?: string;
  readonly timestamp?: number;
}

function apple(answers: Partial<Record<PushEnvironment, Answer>>) {
  return (req: Request): Response => {
    const env = (Object.keys(APNS_HOSTS) as PushEnvironment[]).find((e) =>
      req.url.startsWith(`${APNS_HOSTS[e]}/`),
    );
    const answer = env === undefined ? undefined : answers[env];
    if (answer === undefined)
      return new Response("unexpected", { status: 599 });
    if (answer.status === 200) return new Response("", { status: 200 });
    const { reason, timestamp } = answer;
    return new Response(JSON.stringify({ reason, timestamp }), {
      status: answer.status,
    });
  };
}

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

  it("POSTs the contract's payload with the right headers", async () => {
    handle = mockFetch(() => new Response("", { status: 200 }));
    const result = await sendSilentPush({
      deviceToken: "abcd",
      environment: "production",
      payload: NOTIFICATION,
      collapseId: "x",
      env,
    });
    expect(result).toEqual({ ok: true, status: 200 });
    const call = handle.calls[0];
    expect(call).toBeDefined();
    if (!call) return;
    expect(call.url).toBe("https://api.push.apple.com/3/device/abcd");
    expect(call.headers["apns-push-type"]).toBe("background");
    expect(call.headers["apns-priority"]).toBe("5");
    expect(call.headers["apns-topic"]).toBe("me.isaacmoore.shipped");
    expect(call.headers["apns-collapse-id"]).toBe("x");
    expect(call.headers.authorization?.startsWith("bearer ")).toBe(true);
    const body = JSON.parse(call.body ?? "{}");
    expect(body.aps["content-available"]).toBe(1);
    expect(body.shipped).toEqual(PAYLOAD);
  });

  it("sends a sandbox token to the sandbox host", async () => {
    handle = mockFetch(() => new Response("", { status: 200 }));
    await sendSilentPush({
      deviceToken: "abcd",
      environment: "sandbox",
      payload: NOTIFICATION,
      env,
    });
    expect(handle.calls[0]?.url).toBe(
      "https://api.sandbox.push.apple.com/3/device/abcd",
    );
    expect(handle.calls[0]?.headers["apns-collapse-id"]).toBeUndefined();
  });

  it("reports Apple's reason and timestamp", async () => {
    handle = mockFetch(
      apple({
        production: {
          status: 410,
          reason: "Unregistered",
          timestamp: 1_700_000_000_000,
        },
      }),
    );
    const r = await sendSilentPush({
      deviceToken: "abcd",
      environment: "production",
      payload: NOTIFICATION,
      env,
    });
    expect(r).toEqual({
      ok: false,
      status: 410,
      reason: "Unregistered",
      timestamp: 1_700_000_000_000,
    });
  });

  it("reports a request that got no answer as status 0", async () => {
    handle = mockFetch(() => {
      throw new TypeError("network down");
    });
    const r = await sendSilentPush({
      deviceToken: "abcd",
      environment: "production",
      payload: NOTIFICATION,
      env,
    });
    expect(r).toEqual({ ok: false, status: 0 });
  });

  it("mints a new JWT after Apple refuses ours", async () => {
    handle = mockFetch(
      apple({ production: { status: 403, reason: "ExpiredProviderToken" } }),
    );
    const before = await getApnsJwt(env);
    vi.useFakeTimers();
    vi.setSystemTime(Date.now() + 2000);
    await sendSilentPush({
      deviceToken: "abcd",
      environment: "production",
      payload: NOTIFICATION,
      env,
    });
    expect(await getApnsJwt(env)).not.toBe(before);
    vi.useRealTimers();
  });

  it("keeps a newer JWT when Apple refuses an older one", async () => {
    // The first push's answer waits until the test lets it go; every
    // other push is refused at once.
    let answerFirst: (() => void) | undefined;
    const firstHeld = new Promise<void>((resolve) => {
      answerFirst = resolve;
    });
    let pushes = 0;
    const refuse = apple({
      production: { status: 403, reason: "ExpiredProviderToken" },
    });
    handle = mockFetch(async (req) => {
      pushes += 1;
      if (pushes === 1) await firstHeld;
      return refuse(req);
    });
    const send = () =>
      sendSilentPush({
        deviceToken: "abcd",
        environment: "production",
        payload: NOTIFICATION,
        env,
      });
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-04-17T00:00:00Z"));
    const old = await getApnsJwt(env);
    const late = send(); // sent with `old`, answered later
    await send(); // refused now: `old` is dropped
    vi.setSystemTime(new Date("2026-04-17T00:00:02Z"));
    const fresh = await getApnsJwt(env);
    expect(fresh).not.toBe(old);

    answerFirst?.();
    await late;
    expect(handle.calls[0]?.headers.authorization).toBe(`bearer ${old}`);
    expect(await getApnsJwt(env)).toBe(fresh);
    vi.useRealTimers();
  });
});

// --- What an answer does to the device -------------------------------------

const DEVICE_ID = "6f9619ff-8b86-4d01-b42d-00cf4fc964ff";
const TOKEN = "ab".repeat(32);
const ACCOUNT = 5550001;
const REGISTERED_AT = 1_800_000_000;

async function seedDevice(environment: PushEnvironment): Promise<PushTarget> {
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO accounts (id, login, created_at, updated_at)
       VALUES (?1, 'octo', 1, 1)`,
    ).bind(ACCOUNT),
    env.DB.prepare(
      `INSERT INTO devices
         (device_id, push_token, environment, created_at, updated_at)
       VALUES (?1, ?2, ?3, ?4, ?4)`,
    ).bind(DEVICE_ID, TOKEN, environment, REGISTERED_AT),
    env.DB.prepare(
      "INSERT INTO device_accounts (device_id, account_id) VALUES (?1, ?2)",
    ).bind(DEVICE_ID, ACCOUNT),
  ]);
  return { deviceId: DEVICE_ID, pushToken: TOKEN, environment };
}

async function storedDevice(): Promise<{
  environment: string;
  links: number;
} | null> {
  const row = await env.DB.prepare(
    "SELECT environment FROM devices WHERE device_id = ?1",
  )
    .bind(DEVICE_ID)
    .first<{ environment: string }>();
  const links = await env.DB.prepare(
    "SELECT COUNT(*) AS n FROM device_accounts WHERE device_id = ?1",
  )
    .bind(DEVICE_ID)
    .first<{ n: number }>();
  return row === null
    ? null
    : { environment: row.environment, links: links?.n ?? 0 };
}

describe("pushToDevice", () => {
  let handle: FetchMockHandle | null = null;

  beforeEach(async () => {
    await resetDb();
    _resetApnsJwtCache();
    installP8IntoEnv(await makeTestP8());
  });

  afterEach(() => {
    handle?.restore();
    handle = null;
  });

  function hosts(): string[] {
    return (handle?.calls ?? []).map((c) => new URL(c.url).origin);
  }

  it.each(["production", "sandbox"] as const)(
    "sends a %s device's push to its own host only",
    async (environment) => {
      const target = await seedDevice(environment);
      handle = mockFetch(apple({ [environment]: { status: 200 } }));
      const outcome = await pushToDevice(env, target, NOTIFICATION);
      expect(outcome).toEqual({ kind: "sent", environment });
      expect(hosts()).toEqual([APNS_HOSTS[environment]]);
      expect(await storedDevice()).toEqual({ environment, links: 1 });
    },
  );

  it("keeps a device registered with the wrong environment, and moves it", async () => {
    const target = await seedDevice("production");
    handle = mockFetch(
      apple({
        production: { status: 400, reason: "BadDeviceToken" },
        sandbox: { status: 200 },
      }),
    );
    const outcome = await pushToDevice(env, target, NOTIFICATION);
    expect(outcome).toEqual({ kind: "sent", environment: "sandbox" });
    expect(hosts()).toEqual([APNS_HOSTS.production, APNS_HOSTS.sandbox]);
    expect(await storedDevice()).toEqual({ environment: "sandbox", links: 1 });
  });

  it("removes a device whose token is bad on both hosts", async () => {
    const target = await seedDevice("sandbox");
    handle = mockFetch(
      apple({
        sandbox: { status: 400, reason: "BadDeviceToken" },
        production: { status: 400, reason: "BadDeviceToken" },
      }),
    );
    const outcome = await pushToDevice(env, target, NOTIFICATION);
    expect(outcome).toEqual({ kind: "removed", reason: "BadDeviceToken" });
    expect(await storedDevice()).toBeNull();
  });

  it("keeps the device when the other host can't say", async () => {
    const target = await seedDevice("production");
    handle = mockFetch(
      apple({
        production: { status: 400, reason: "BadDeviceToken" },
        sandbox: { status: 503, reason: "ServiceUnavailable" },
      }),
    );
    const outcome = await pushToDevice(env, target, NOTIFICATION);
    expect(outcome).toEqual({
      kind: "failed",
      status: 400,
      reason: "BadDeviceToken",
    });
    expect(await storedDevice()).toEqual({
      environment: "production",
      links: 1,
    });
  });

  it("removes an unregistered device without trying the other host", async () => {
    const target = await seedDevice("production");
    handle = mockFetch(
      apple({
        production: {
          status: 410,
          reason: "Unregistered",
          timestamp: (REGISTERED_AT + 60) * 1000,
        },
      }),
    );
    const outcome = await pushToDevice(env, target, NOTIFICATION);
    expect(outcome).toEqual({ kind: "removed", reason: "Unregistered" });
    expect(hosts()).toEqual([APNS_HOSTS.production]);
    expect(await storedDevice()).toBeNull();
  });

  it("keeps a device that registered again after Apple's time", async () => {
    const target = await seedDevice("production");
    handle = mockFetch(
      apple({
        production: {
          status: 410,
          reason: "Unregistered",
          timestamp: (REGISTERED_AT - 60) * 1000,
        },
      }),
    );
    await pushToDevice(env, target, NOTIFICATION);
    expect(await storedDevice()).toEqual({
      environment: "production",
      links: 1,
    });
  });

  it("leaves a device alone once it has a new token", async () => {
    const target = await seedDevice("production");
    await env.DB.prepare(
      "UPDATE devices SET push_token = ?2 WHERE device_id = ?1",
    )
      .bind(DEVICE_ID, "cd".repeat(32))
      .run();
    handle = mockFetch(
      apple({ production: { status: 410, reason: "Unregistered" } }),
    );
    await pushToDevice(env, target, NOTIFICATION);
    expect(await storedDevice()).toEqual({
      environment: "production",
      links: 1,
    });
  });

  it.each([
    { status: 400, reason: "DeviceTokenNotForTopic" },
    { status: 403, reason: "InvalidProviderToken" },
    { status: 429, reason: "TooManyRequests" },
    { status: 503, reason: "ServiceUnavailable" },
  ])("keeps the device on $status $reason", async (answer) => {
    const target = await seedDevice("production");
    handle = mockFetch(apple({ production: answer }));
    const outcome = await pushToDevice(env, target, NOTIFICATION);
    expect(outcome).toEqual({ kind: "failed", ...answer });
    expect(hosts()).toEqual([APNS_HOSTS.production]);
    expect(await storedDevice()).toEqual({
      environment: "production",
      links: 1,
    });
  });
});
