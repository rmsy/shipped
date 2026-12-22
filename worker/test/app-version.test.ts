import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  createExecutionContext,
  env,
  waitOnExecutionContext,
} from "cloudflare:test";

import { Hono } from "hono";

import app from "../src/index";
import { _resetJwksCacheForTests } from "../src/app-check";
import {
  _resetMinimumForTests,
  APP_VERSION_HEADER,
  MINIMUM_VERSION_HEADER,
  RELEASES,
  appVersions,
  compareVersions,
  nextMinimum,
  parseAppVersion,
  raiseMinimum,
  storedMinimum,
  utcDay,
  type Release,
  type SeenVersion,
} from "../src/app-version";
import { LINK_KEYS_HEADER } from "../src/contract";
import type { Env } from "../src/env";
import {
  appCheckJwksHandler,
  envWithFakeLimiters,
  expectError,
  mockFetch,
  resetDb,
  seedAccount,
  signWebhook,
  withValidAppCheck,
  type FetchMockHandle,
} from "./helpers";

const RELEASED: readonly Release[] = [
  { version: "1.0", released: "2027-09-01" },
  { version: "1.1", released: "2027-12-01" },
];

/** The Worker as it is once RELEASED are in contract/releases.json. */
const releasedApp = new Hono<{ Bindings: Env }>();
releasedApp.use("*", appVersions(RELEASED));
releasedApp.route("/", app);

let workerEnv: Env;
let handle: FetchMockHandle;

beforeEach(async () => {
  await resetDb();
  _resetJwksCacheForTests();
  _resetMinimumForTests();
  ({ env: workerEnv } = envWithFakeLimiters());
  handle = mockFetch(
    appCheckJwksHandler(() => new Response("{}", { status: 200 })),
  );
});

afterEach(() => {
  handle.restore();
  vi.restoreAllMocks();
  vi.useRealTimers();
});

const DAY = 24 * 60 * 60;
const seconds = (day: string) => Date.parse(day) / 1000;

async function call(
  path: string,
  opts: { appVersion?: string; keys?: string; appCheck?: boolean } = {},
  worker: Pick<typeof app, "request"> = releasedApp,
): Promise<Response> {
  const headers: Record<string, string> = {};
  if (opts.appVersion !== undefined) {
    headers[APP_VERSION_HEADER] = opts.appVersion;
  }
  if (opts.keys !== undefined) headers[LINK_KEYS_HEADER] = opts.keys;
  const init: RequestInit = { headers };
  const ctx = createExecutionContext();
  const res = await worker.request(
    `http://worker.test${path}`,
    opts.appCheck === false ? init : await withValidAppCheck(init),
    workerEnv,
    ctx,
  );
  await waitOnExecutionContext(ctx);
  return res;
}

async function seenVersions(): Promise<SeenVersion[]> {
  return (
    await env.DB.prepare(
      `SELECT version, last_seen AS lastSeen FROM app_versions
        ORDER BY version`,
    ).all<SeenVersion>()
  ).results;
}

async function setMinimum(version: string): Promise<void> {
  await env.DB.prepare(
    "INSERT OR REPLACE INTO minimum_app_version VALUES (1, ?1, 0)",
  )
    .bind(version)
    .run();
}

describe("parseAppVersion", () => {
  it.each([
    ["1.0 (42)", "1.0"],
    ["1.10.3 (7)", "1.10.3"],
    ["2 (1.2.3)", "2"],
    ["0.1.0 (1)", "0.1.0"],
  ])("reads %s", (header, version) => {
    expect(parseAppVersion(header)).toEqual({ version, full: header });
  });

  it.each([
    undefined,
    "",
    "1.0",
    "1.0 (42",
    "1.0(42)",
    "1.0  (42)",
    "1.0 ()",
    "v1.0 (42)",
    "1.0-beta (42)",
    "1.0.0.0 (42)",
    "1. (42)",
    "01.0 (42)",
    "-1.0 (42)",
    "1.0 (42), 1.1 (43)",
    "1.0 (42)\n",
    `${"9".repeat(400)}.0 (1)`,
    "Shipped/0.1 (iOS)",
  ])("takes %j as missing", (header) => {
    expect(parseAppVersion(header)).toBeNull();
  });
});

describe("compareVersions", () => {
  it("compares number by number", () => {
    expect(compareVersions("1.10", "1.9")).toBeGreaterThan(0);
    expect(compareVersions("1.9.9", "2")).toBeLessThan(0);
    expect(compareVersions("1.0.1", "1.0")).toBeGreaterThan(0);
    expect(compareVersions("1.0", "1.0.0")).toBe(0);
  });
});

describe("contract/releases.json", () => {
  it("names each release once, oldest first, with real days", () => {
    for (const { version, released } of RELEASES) {
      expect(parseAppVersion(`${version} (1)`)?.version).toBe(version);
      expect(utcDay(seconds(released))).toBe(released);
    }
    RELEASES.slice(1).forEach((release, i) => {
      const before = RELEASES[i] ?? release;
      expect(
        compareVersions(release.version, before.version),
        release.version,
      ).toBeGreaterThan(0);
      // The App Store takes no version below the last one.
      expect(release.released >= before.released, release.version).toBe(true);
    });
  });
});

describe("nextMinimum", () => {
  const TODAY = "2028-06-30";
  const LONG_AGO = "2028-03-01";
  const V10: Release = { version: "1.0", released: "2027-09-01" };
  const V11: Release = { version: "1.1", released: "2027-12-01" };
  const V12: Release = { version: "1.2", released: "2028-03-01" };
  const all = [V10, V11, V12];

  const seenOn = (days: Record<string, string>): SeenVersion[] =>
    Object.entries(days).map(([version, lastSeen]) => ({ version, lastSeen }));
  const next = (
    seen: Record<string, string>,
    opts: { releases?: Release[]; current?: string; today?: string } = {},
  ) =>
    nextMinimum({
      releases: opts.releases ?? all,
      seen: seenOn(seen),
      current: opts.current ?? null,
      today: opts.today ?? TODAY,
    });

  it("is the oldest version still calling", () => {
    expect(next({ "1.0": TODAY, "1.1": TODAY, "1.2": TODAY })).toBe("1.0");
    expect(next({ "1.0": LONG_AGO, "1.1": TODAY, "1.2": TODAY })).toBe("1.1");
  });

  it("counts a version never seen as in use, since it may be newly listed", () => {
    expect(next({ "1.1": TODAY, "1.2": TODAY })).toBe("1.0");
    expect(next({ "1.0": "2028-05-01", "1.2": TODAY })).toBe("1.1");
    expect(next({})).toBe("1.0");
    // Not for longer than 12 months.
    expect(next({}, { today: "2028-09-02" })).toBe("1.1");
  });

  it("drops a version that hasn't called in 30 days", () => {
    expect(next({ "1.0": "2028-05-31", "1.1": TODAY })).toBe("1.0");
    expect(next({ "1.0": "2028-05-30", "1.1": TODAY })).toBe("1.1");
  });

  it("drops a version released more than 12 months ago, still calling or not", () => {
    const seen = { "1.0": "2028-09-02", "1.1": "2028-09-02" };
    expect(next(seen, { today: "2028-09-01" })).toBe("1.0");
    expect(next(seen, { today: "2028-09-02" })).toBe("1.1");
  });

  it("is never lowered", () => {
    expect(next({ "1.0": TODAY }, { current: "1.1" })).toBe("1.1");
    expect(next({ "1.1": TODAY }, { current: "1.1" })).toBe("1.1");
  });

  it("never passes the newest version that has been out 30 days", () => {
    // 1.0 is too old and its replacement came out yesterday.
    const releases = [V10, { version: "1.1", released: "2028-09-30" }];
    const seen = { "1.0": "2028-10-29", "1.1": "2028-10-29" };
    expect(next(seen, { releases, today: "2028-10-01" })).toBe("1.0");
    expect(next(seen, { releases, today: "2028-10-29" })).toBe("1.0");
    expect(next(seen, { releases, today: "2028-10-30" })).toBe("1.1");
  });

  it("sets none while no version has been out 30 days", () => {
    const releases = [{ version: "1.0", released: "2028-06-29" }];
    expect(next({ "1.0": TODAY }, { releases })).toBeNull();
  });

  it("stays as it is with no release, or none in use", () => {
    expect(next({ "1.0": TODAY }, { releases: [] })).toBeNull();
    const none = { "1.0": LONG_AGO, "1.1": LONG_AGO, "1.2": LONG_AGO };
    expect(next(none, { current: "1.0" })).toBe("1.0");
    expect(next(none)).toBeNull();
  });

  it("ignores versions never released, such as TestFlight's", () => {
    const seen = { "0.9": TODAY, "1.0": LONG_AGO, "1.1": LONG_AGO };
    expect(next({ ...seen, "1.1.5": TODAY, "1.2": TODAY })).toBe("1.2");
  });

  it("compares versions as numbers", () => {
    const releases = [
      { version: "1.9", released: "2028-01-01" },
      { version: "1.10", released: "2028-01-02" },
    ];
    const seen = { "1.9": LONG_AGO, "1.10": TODAY };
    expect(next(seen, { releases, current: "1.9" })).toBe("1.10");
  });
});

describe("raiseMinimum", () => {
  const now = seconds("2028-02-01");

  const see = (version: string, day: string) =>
    env.DB.prepare("INSERT OR REPLACE INTO app_versions VALUES (?1, ?2)")
      .bind(version, day)
      .run();

  it("stores each raise, logs it, and never goes back down", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => undefined);
    await see("1.0", "2028-02-01");
    await raiseMinimum(env.DB, now, RELEASED);
    expect(await storedMinimum(env.DB)).toBe("1.0");
    expect(log).toHaveBeenLastCalledWith(
      "app version: minimum raised from none to 1.0",
    );

    await see("1.1", "2028-03-10");
    await raiseMinimum(env.DB, now + 38 * DAY, RELEASED);
    expect(await storedMinimum(env.DB)).toBe("1.1");
    expect(log).toHaveBeenLastCalledWith(
      "app version: minimum raised from 1.0 to 1.1",
    );

    await see("1.0", "2028-03-10");
    await raiseMinimum(env.DB, now + 38 * DAY, RELEASED);
    expect(await storedMinimum(env.DB)).toBe("1.1");
    expect(log).toHaveBeenCalledTimes(2);
  });

  it("is part of the daily job", async () => {
    vi.spyOn(console, "log").mockImplementation(() => undefined);
    const prepared = vi.spyOn(env.DB, "prepare");
    await app.scheduled(
      { cron: "", scheduledTime: Date.now(), noRetry: () => undefined },
      workerEnv,
    );
    expect(prepared.mock.calls.flat().join("\n")).toContain(
      "FROM app_versions",
    );
  });
});

describe("versions seen", () => {
  it("is one row per version, written once a day", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: Date.now() });
    const today = utcDay(Date.now() / 1000);
    // Counts the rows really written: a trigger sees no skipped update.
    await env.DB.batch([
      env.DB.prepare("CREATE TABLE writes (version TEXT)"),
      ...["INSERT", "UPDATE"].map((write) =>
        env.DB.prepare(
          `CREATE TRIGGER count_${write} AFTER ${write} ON app_versions
           BEGIN INSERT INTO writes VALUES (new.version); END`,
        ),
      ),
    ]);
    const writes = () =>
      env.DB.prepare("SELECT count(*) AS n FROM writes").first<number>("n");

    await call("/log", { appVersion: "1.0 (42)" });
    // Another build of the version, the same day.
    await call("/log", { appVersion: "1.0 (43)" });
    expect(await writes()).toBe(1);
    await call("/log", { appVersion: "1.1 (50)" });
    expect(await seenVersions()).toEqual([
      { version: "1.0", lastSeen: today },
      { version: "1.1", lastSeen: today },
    ]);

    vi.setSystemTime(Date.now() + DAY * 1000);
    await call("/log", { appVersion: "1.0 (43)" });
    expect(await writes()).toBe(3);
    expect(await seenVersions()).toEqual([
      { version: "1.0", lastSeen: utcDay(Date.now() / 1000) },
      { version: "1.1", lastSeen: today },
    ]);
  });

  it("is only of released versions, as the release names them", async () => {
    await call("/log", { appVersion: "0.9 (12)" });
    await call("/log", { appVersion: "999.9 (1)" });
    expect(await seenVersions()).toEqual([]);

    await call("/log", { appVersion: "1.0.0 (42)" });
    expect((await seenVersions()).map((s) => s.version)).toEqual(["1.0"]);
  });

  it("never stops an answer when a version can't be noted", async () => {
    const error = vi
      .spyOn(console, "error")
      .mockImplementation(() => undefined);
    const key = await seedAccount(5550001);
    await env.DB.prepare("DROP TABLE app_versions").run();
    const res = await call("/log", { keys: key, appVersion: "1.0 (42)" });
    expect(res.status).toBe(200);
    expect(error).toHaveBeenCalledWith(
      "app version: not noted",
      expect.anything(),
    );
  });

  it.each([
    ["no version", {}, 400, "invalidRequest"],
    [
      "a malformed version",
      { appVersion: "1.0; DROP TABLE devices" },
      400,
      "invalidRequest",
    ],
    [
      "a version without App Check",
      { appVersion: "1.0 (42)", appCheck: false },
      401,
      "appCheckFailed",
    ],
  ] as const)(
    "notes nothing for %s, and answers as ever",
    async (_, opts, status, code) => {
      await expectError(await call("/log", opts), status, code);
      expect(await seenVersions()).toEqual([]);
    },
  );
});

describe("the minimum on answers", () => {
  const minimumOf = (res: Response) => res.headers.get(MINIMUM_VERSION_HEADER);
  const ask = (path: string, opts: Parameters<typeof call>[1] = {}) =>
    call(path, opts, app);

  it("is left out while there is none", async () => {
    const res = await ask("/log", { appVersion: "1.0 (42)" });
    expect(minimumOf(res)).toBeNull();
  });

  it("is on every answer to the app, errors included", async () => {
    await setMinimum("1.1");
    const key = await seedAccount(5550001);

    const ok = await ask("/log", { keys: key });
    expect(ok.status).toBe(200);
    expect(minimumOf(ok)).toBe("1.1");

    const answers: [Response, number][] = [
      [await ask("/log"), 400],
      [await ask("/log", { appCheck: false }), 401],
      [await ask("/device/nope"), 404],
      [await ask("/nowhere", { appCheck: false }), 404],
      [await ask("/accounts/1", { appCheck: false }), 401],
      [
        await app.request(
          "http://worker.test/oauth/refresh",
          await withValidAppCheck({
            method: "POST",
            headers: { "content-type": "application/json" },
            body: JSON.stringify({ refresh_token: "r" }),
          }),
          workerEnv,
        ),
        200,
      ],
    ];
    for (const [res, status] of answers) {
      expect(res.status).toBe(status);
      expect(minimumOf(res)).toBe("1.1");
    }
  });

  it("is on the answer to a failure no route handled", async () => {
    await setMinimum("1.1");
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    const key = await seedAccount(5550001);
    await env.DB.prepare("DROP TABLE commit_log").run();
    const res = await ask("/log", { keys: key });
    await expectError(res, 500, "internal");
    expect(minimumOf(res)).toBe("1.1");
  });

  it("is not on the webhook's answers or /health's", async () => {
    await setMinimum("1.1");
    const body = JSON.stringify({ zen: "z", hook_id: 1 });
    const ctx = createExecutionContext();
    const ping = await app.request(
      "http://worker.test/github/webhook",
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "x-github-event": "ping",
          "x-github-delivery": "d",
          "x-hub-signature-256": await signWebhook(
            body,
            env.GITHUB_WEBHOOK_SECRET,
          ),
          [APP_VERSION_HEADER]: "1.0 (42)",
        },
        body,
      },
      workerEnv,
      ctx,
    );
    await waitOnExecutionContext(ctx);
    expect(ping.status).toBe(200);
    expect(minimumOf(ping)).toBeNull();

    const unsigned = await app.request(
      "http://worker.test/github/webhook",
      { method: "POST", body },
      workerEnv,
    );
    expect(unsigned.status).toBe(401);
    expect(minimumOf(unsigned)).toBeNull();
    expect(await seenVersions()).toEqual([]);
  });

  it("is read once every five minutes, not on every call", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: Date.now() });
    const prepared = vi.spyOn(env.DB, "prepare");
    const reads = () =>
      prepared.mock.calls.filter(([sql]) => sql.includes("minimum_app_version"))
        .length;
    const answer = async () =>
      minimumOf(await ask("/nowhere", { appCheck: false }));

    expect(await answer()).toBeNull();
    expect(await answer()).toBeNull();
    expect(reads()).toBe(1);

    await setMinimum("1.1");
    vi.setSystemTime(Date.now() + 5 * 60 * 1000);
    prepared.mockClear();
    expect(await answer()).toBe("1.1");
    expect(await answer()).toBe("1.1");
    expect(reads()).toBe(1);
  });

  it("stays the last one read while it can't be read, and comes back soon after", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: Date.now() });
    const error = vi
      .spyOn(console, "error")
      .mockImplementation(() => undefined);
    await setMinimum("1.1");
    await ask("/nowhere");
    await env.DB.prepare(
      "ALTER TABLE minimum_app_version RENAME TO moved_away",
    ).run();
    vi.setSystemTime(Date.now() + 5 * 60 * 1000);
    for (const _ of [1, 2]) {
      expect(minimumOf(await ask("/nowhere"))).toBe("1.1");
    }
    expect(error).toHaveBeenCalledOnce();

    await env.DB.prepare(
      "ALTER TABLE moved_away RENAME TO minimum_app_version",
    ).run();
    await setMinimum("1.2");
    vi.setSystemTime(Date.now() + 10 * 1000);
    expect(minimumOf(await ask("/nowhere"))).toBe("1.2");
  });

  it("holds up no answer when its read is stuck, and then not the next", async () => {
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    await setMinimum("1.1");
    let reads = 0;
    const stuck = new Proxy(env.DB, {
      get: (db, property) =>
        property === "prepare"
          ? (sql: string) =>
              sql.includes("minimum_app_version")
                ? { first: () => new Promise(() => void reads++) }
                : db.prepare(sql)
          : (Reflect.get(db, property) as unknown),
    });
    for (const _ of [1, 2]) {
      const res = await app.request(
        "http://worker.test/nowhere",
        {},
        { ...workerEnv, DB: stuck },
      );
      await expectError(res, 404, "notFound");
      expect(minimumOf(res)).toBeNull();
    }
    expect(reads).toBe(1);
  });

  it("never stops an answer: without its table, the route still answers", async () => {
    const error = vi
      .spyOn(console, "error")
      .mockImplementation(() => undefined);
    const key = await seedAccount(5550001);
    await env.DB.prepare("DROP TABLE minimum_app_version").run();
    const res = await ask("/log", { keys: key, appVersion: "1.0 (42)" });
    expect(res.status).toBe(200);
    expect(minimumOf(res)).toBeNull();
    expect(error).toHaveBeenCalledOnce();
  });
});
