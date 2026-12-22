import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  createExecutionContext,
  env,
  waitOnExecutionContext,
} from "cloudflare:test";

import app from "../src/index";
import { _resetJwksCacheForTests } from "../src/app-check";
import { APP_VERSION_HEADER } from "../src/app-version";
import {
  LINK_KEYS_HEADER,
  registerResponseSchema,
  type PushEnvironment,
} from "../src/contract";
import { devicesForAccounts } from "../src/devices";
import type { Env } from "../src/env";
import { hashLinkKey, insertKeyStatement, newLinkKey } from "../src/link-keys";
import {
  appCheckJwksHandler,
  envWithFakeLimiters,
  expectError,
  mockFetch,
  resetDb,
  seedAccount,
  withValidAppCheck,
  type FakeLimiter,
  type FetchMockHandle,
} from "./helpers";

let registerLimit: FakeLimiter;
let workerEnv: Env;
let handle: FetchMockHandle | null = null;

beforeEach(async () => {
  await resetDb();
  _resetJwksCacheForTests();
  ({ env: workerEnv, register: registerLimit } = envWithFakeLimiters());
  handle = mockFetch(
    appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
  );
});

afterEach(() => {
  handle?.restore();
  handle = null;
  vi.restoreAllMocks();
});

// --- Seeding ------------------------------------------------------------------

const DEVICE = "6f9619ff-8b86-4d01-b42d-00cf4fc964ff";
const OTHER_DEVICE = "0b4c1f2e-3d5a-4e6f-9a8b-7c6d5e4f3a2b";
const TOKEN = "ab".repeat(32);
const NEW_TOKEN = "cd".repeat(32);

// --- Requests -----------------------------------------------------------------

async function call(
  method: string,
  path: string,
  opts: {
    body?: unknown;
    keys?: string;
    appVersion?: string | undefined;
    appCheck?: boolean;
    rawBody?: string;
  } = {},
): Promise<Response> {
  const headers: Record<string, string> = {};
  if (opts.body !== undefined || opts.rawBody !== undefined) {
    headers["content-type"] = "application/json";
  }
  if (opts.keys !== undefined) headers[LINK_KEYS_HEADER] = opts.keys;
  if (opts.appVersion !== undefined) {
    headers[APP_VERSION_HEADER] = opts.appVersion;
  }
  const body =
    opts.rawBody ??
    (opts.body === undefined ? null : JSON.stringify(opts.body));
  const init: RequestInit = { method, headers, body };
  const ctx = createExecutionContext();
  const res = await app.request(
    `http://worker.test${path}`,
    opts.appCheck === false ? init : await withValidAppCheck(init),
    workerEnv,
    ctx,
  );
  await waitOnExecutionContext(ctx);
  return res;
}

function register(
  linkKeys: string[],
  opts: {
    deviceId?: string;
    pushToken?: string;
    environment?: PushEnvironment;
    appVersion?: string | undefined;
  } = {},
): Promise<Response> {
  return call("POST", "/device/register", {
    appVersion: opts.appVersion,
    body: {
      deviceId: opts.deviceId ?? DEVICE,
      pushToken: opts.pushToken ?? TOKEN,
      environment: opts.environment ?? "production",
      linkKeys,
    },
  });
}

function putState(body: Record<string, unknown>, keys: string) {
  return call("PUT", "/device/state", {
    body: { deviceId: DEVICE, ...body },
    keys,
  });
}

// --- Reading the database -------------------------------------------------------

interface StoredDevice {
  device_id: string;
  push_token: string;
  environment: string;
  push_mode: string;
  goal_met_until: number | null;
  commits_left: number | null;
}

async function storedDevices(): Promise<StoredDevice[]> {
  return (
    await env.DB.prepare(
      `SELECT device_id, push_token, environment, push_mode, goal_met_until,
              commits_left
         FROM devices ORDER BY device_id`,
    ).all<StoredDevice>()
  ).results;
}

async function linksOf(deviceId: string): Promise<number[]> {
  return (
    await env.DB.prepare(
      "SELECT account_id FROM device_accounts WHERE device_id = ?1 ORDER BY account_id",
    )
      .bind(deviceId)
      .all<{ account_id: number }>()
  ).results.map((r) => r.account_id);
}

// --- POST /device/register ----------------------------------------------------

describe("POST /device/register", () => {
  it("keeps the app version the device last registered with", async () => {
    const key = await seedAccount(5550001);
    const versionAfter = async (appVersion?: string) => {
      const res = await register([key], { appVersion });
      expect(res.status).toBe(200);
      return env.DB.prepare(
        "SELECT app_version FROM devices WHERE device_id = ?1",
      )
        .bind(DEVICE)
        .first<string | null>("app_version");
    };
    expect(await versionAfter()).toBeNull();
    expect(await versionAfter("1.0 (42)")).toBe("1.0 (42)");
    expect(await versionAfter("1.1 (57)")).toBe("1.1 (57)");
    // Malformed is the same as missing.
    expect(await versionAfter("one point two")).toBeNull();
  });

  it("still registers when the app version can't be kept", async () => {
    const error = vi
      .spyOn(console, "error")
      .mockImplementation(() => undefined);
    const key = await seedAccount(5550001);
    // As before migration 0004.
    await env.DB.prepare("ALTER TABLE devices DROP COLUMN app_version").run();
    const res = await register([key], { appVersion: "1.0 (42)" });
    expect(res.status).toBe(200);
    expect(await linksOf(DEVICE)).toEqual([5550001]);
    expect(error).toHaveBeenCalledOnce();
  });

  it("links each good key and refuses a bad one, in order", async () => {
    const good = await seedAccount(5550001);
    const res = await register([newLinkKey(), good]);
    expect(res.status).toBe(200);
    const body = registerResponseSchema.parse(await res.json());
    expect(body.results).toEqual([
      { status: "refused", code: "badLinkKey" },
      {
        status: "linked",
        account: { id: 5550001, login: "user5550001", state: "active" },
      },
    ]);
    expect(await linksOf(DEVICE)).toEqual([5550001]);
    expect(await storedDevices()).toEqual([
      {
        device_id: DEVICE,
        push_token: TOKEN,
        environment: "production",
        push_mode: "never",
        goal_met_until: null,
        commits_left: null,
      },
    ]);
  });

  it("refuses the key of an account that needs reconnecting", async () => {
    const key = await seedAccount(5550001, "needsReconnect", [41]);
    const res = await register([key]);
    const body = registerResponseSchema.parse(await res.json());
    expect(body.results).toEqual([
      { status: "refused", code: "needsReconnect" },
    ]);
    expect(await linksOf(DEVICE)).toEqual([]);
    expect(await storedDevices()).toEqual([]);
  });

  it("refuses the key of an account the App is installed nowhere for", async () => {
    const key = await seedAccount(5550001, "needsReconnect");
    const res = await register([key]);
    const body = registerResponseSchema.parse(await res.json());
    expect(body.results).toEqual([
      { status: "refused", code: "appNotInstalled" },
    ]);
    expect(await linksOf(DEVICE)).toEqual([]);
    expect(await storedDevices()).toEqual([]);
  });

  it("links an account once when two of its keys are sent", async () => {
    const first = await seedAccount(5550001);
    const second = newLinkKey();
    await insertKeyStatement(
      env.DB,
      5550001,
      await hashLinkKey(second),
      1,
    ).run();
    const res = await register([first, second]);
    const body = registerResponseSchema.parse(await res.json());
    expect(body.results.map((r) => r.status)).toEqual(["linked", "linked"]);
    expect(await linksOf(DEVICE)).toEqual([5550001]);
  });

  it("replaces the device's links when it registers again", async () => {
    const a = await seedAccount(5550001);
    const b = await seedAccount(5550002);
    const c = await seedAccount(5550003);
    await register([a, b]);
    expect(await linksOf(DEVICE)).toEqual([5550001, 5550002]);
    await register([b, c]);
    expect(await linksOf(DEVICE)).toEqual([5550002, 5550003]);
  });

  it("replaces the push token and environment, keeping the device's state", async () => {
    const key = await seedAccount(5550001);
    await register([key]);
    expect(
      (await putState({ pushMode: "everyCommit", commitsLeft: 2 }, key)).status,
    ).toBe(204);

    await register([key], { pushToken: NEW_TOKEN, environment: "sandbox" });
    const [device] = await storedDevices();
    expect(device).toMatchObject({
      push_token: NEW_TOKEN,
      environment: "sandbox",
      push_mode: "everyCommit",
      commits_left: 2,
    });
    expect(await storedDevices()).toHaveLength(1);
  });

  it("takes a push token over from a device that held it before", async () => {
    const key = await seedAccount(5550001);
    await register([key], { deviceId: OTHER_DEVICE });
    await register([key]);
    expect((await storedDevices()).map((d) => d.device_id)).toEqual([DEVICE]);
    expect(await linksOf(OTHER_DEVICE)).toEqual([]);
    expect(await linksOf(DEVICE)).toEqual([5550001]);
  });

  it("changes nothing when every key is refused", async () => {
    const key = await seedAccount(5550001);
    await register([key]);
    const res = await register([newLinkKey()], { pushToken: NEW_TOKEN });
    expect(res.status).toBe(200);
    expect(await linksOf(DEVICE)).toEqual([5550001]);
    expect((await storedDevices()).map((d) => d.push_token)).toEqual([TOKEN]);
  });

  it("adds no device and takes no token without a good key", async () => {
    const key = await seedAccount(5550001);
    await register([key]);
    const res = await register([newLinkKey()], { deviceId: OTHER_DEVICE });
    expect(res.status).toBe(200);
    expect((await storedDevices()).map((d) => d.device_id)).toEqual([DEVICE]);
    expect(await linksOf(DEVICE)).toEqual([5550001]);
  });

  it.each([
    ["no body", undefined],
    ["a bad environment", { environment: "development" }],
    ["an upper-case token", { pushToken: "AB".repeat(32) }],
    ["no keys", { linkKeys: [] }],
    ["a malformed key", { linkKeys: ["short"] }],
    ["eleven keys", { linkKeys: Array.from({ length: 11 }, newLinkKey) }],
    ["a bad device ID", { deviceId: "phone" }],
  ])("refuses %s", async (_, change) => {
    const res =
      change === undefined
        ? await call("POST", "/device/register", { rawBody: "{" })
        : await call("POST", "/device/register", {
            body: {
              deviceId: DEVICE,
              pushToken: TOKEN,
              environment: "production",
              linkKeys: [newLinkKey()],
              ...change,
            },
          });
    await expectError(res, 400, "invalidRequest");
    expect(await storedDevices()).toEqual([]);
  });

  it("is limited per device", async () => {
    const key = await seedAccount(5550001);
    registerLimit.allow = false;
    const res = await register([key]);
    const body = await expectError(res, 429, "rateLimited");
    expect(body.retryAfter).toBe(60);
    expect(res.headers.get("retry-after")).toBe("60");
    expect(registerLimit.keys).toEqual([`device:${DEVICE}`]);
    expect(await storedDevices()).toEqual([]);
  });
});

// --- DELETE /device/:pushToken --------------------------------------------------

describe("DELETE /device/:pushToken", () => {
  it("removes the device and its links", async () => {
    const key = await seedAccount(5550001);
    await register([key]);
    await register([key], { deviceId: OTHER_DEVICE, pushToken: NEW_TOKEN });
    const res = await call("DELETE", `/device/${TOKEN}`);
    expect(res.status).toBe(204);
    expect((await storedDevices()).map((d) => d.device_id)).toEqual([
      OTHER_DEVICE,
    ]);
    expect(await linksOf(DEVICE)).toEqual([]);
    expect(await linksOf(OTHER_DEVICE)).toEqual([5550001]);
  });

  it("answers 204 for a token it doesn't hold", async () => {
    expect((await call("DELETE", `/device/${TOKEN}`)).status).toBe(204);
  });

  it("refuses a malformed token", async () => {
    await expectError(
      await call("DELETE", "/device/not-a-token"),
      400,
      "invalidRequest",
    );
  });
});

// --- PUT /device/state ------------------------------------------------------------

describe("PUT /device/state", () => {
  it("stores the state exactly as sent, clearing what is left out", async () => {
    const key = await seedAccount(5550001);
    await register([key]);
    const sent = {
      pushMode: "bigMoments",
      goalMetUntil: 1_800_000_000,
      commitsLeft: 0,
    };
    expect((await putState(sent, key)).status).toBe(204);
    expect((await storedDevices())[0]).toMatchObject({
      push_mode: "bigMoments",
      goal_met_until: 1_800_000_000,
      commits_left: 0,
    });

    expect((await putState({ pushMode: "never" }, key)).status).toBe(204);
    expect((await storedDevices())[0]).toMatchObject({
      push_mode: "never",
      goal_met_until: null,
      commits_left: null,
    });
  });

  it("refuses a key of an account the device isn't linked to", async () => {
    const mine = await seedAccount(5550001);
    const other = await seedAccount(5550002);
    await register([mine]);
    await expectError(
      await putState({ pushMode: "everyCommit" }, other),
      401,
      "badLinkKey",
    );
    expect((await storedDevices())[0]?.push_mode).toBe("never");
  });

  it("answers notFound for a device that never registered", async () => {
    const key = await seedAccount(5550001);
    await expectError(
      await putState({ pushMode: "everyCommit" }, key),
      404,
      "notFound",
    );
  });

  it("refuses a missing key header and a bad body", async () => {
    const key = await seedAccount(5550001);
    await register([key]);
    await expectError(
      await call("PUT", "/device/state", {
        body: { deviceId: DEVICE, pushMode: "never" },
      }),
      400,
      "invalidRequest",
    );
    await expectError(
      await putState({ pushMode: "sometimes" }, key),
      400,
      "invalidRequest",
    );
    await expectError(
      await putState({ pushMode: "never", commitsLeft: -1 }, key),
      400,
      "invalidRequest",
    );
  });
});

// --- App Check ---------------------------------------------------------------------

describe("App Check", () => {
  it.each([
    ["POST", "/device/register"],
    ["DELETE", `/device/${TOKEN}`],
    ["PUT", "/device/state"],
    ["GET", "/log"],
  ])("is required by %s %s", async (method, path) => {
    const key = await seedAccount(5550001);
    const res = await call(method, path, {
      appCheck: false,
      keys: key,
      ...(method === "POST" || method === "PUT"
        ? {
            body: {
              deviceId: DEVICE,
              pushToken: TOKEN,
              environment: "production",
              linkKeys: [key],
              pushMode: "never",
            },
          }
        : {}),
    });
    await expectError(res, 401, "appCheckFailed");
    expect(await storedDevices()).toEqual([]);
    expect(registerLimit.keys).toEqual([]);
  });
});

// --- devicesForAccounts ----------------------------------------------------------

describe("devicesForAccounts", () => {
  it("lists each linked device once, with the accounts it hears", async () => {
    const a = await seedAccount(5550001);
    const b = await seedAccount(5550002);
    const c = await seedAccount(5550003);
    await register([a, b]);
    await register([c], {
      deviceId: OTHER_DEVICE,
      pushToken: NEW_TOKEN,
      environment: "sandbox",
    });

    const found = await devicesForAccounts(env.DB, [5550001, 5550002]);
    expect(found).toEqual([
      {
        deviceId: DEVICE,
        pushToken: TOKEN,
        environment: "production",
        pushMode: "never",
        goalMetUntil: null,
        commitsLeft: null,
        accountIds: [5550001, 5550002],
      },
    ]);
    expect(await devicesForAccounts(env.DB, [])).toEqual([]);
    expect((await devicesForAccounts(env.DB, [5550003]))[0]?.deviceId).toBe(
      OTHER_DEVICE,
    );
  });
});
