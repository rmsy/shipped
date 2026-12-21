import { beforeEach, describe, expect, it } from "vitest";
import {
  createExecutionContext,
  env,
  waitOnExecutionContext,
} from "cloudflare:test";

import pushBody from "../../contract/fixtures/github/push/squash-merged-to-main.json?raw";
import {
  CheckFailed,
  readOptions,
  smoke,
  UsageError,
  WEBHOOK_HOSTS,
  type SmokeOptions,
} from "../scripts/smoke";
import app from "../src/index";
import type { Env } from "../src/env";
import type { WranglerEnvironment } from "./env";
import { resetDb } from "./helpers";

const VERSION = "0b1c2d3e-4f50-6172-8394-a5b6c7d8e9f0";
const PRODUCTION = "https://shipped.rmsy.workers.dev";
const STAGING = "https://shipped-staging.rmsy.workers.dev";
const NEWEST = env.TEST_MIGRATIONS.at(-1)?.name ?? "";

const workerEnv: Env = {
  ...env,
  CF_VERSION_METADATA: { id: VERSION, tag: "", timestamp: "" },
  EMAIL_HASH_KEY: "an-email-hash-key-for-tests-only-0123456789",
};

const production: SmokeOptions = {
  address: PRODUCTION,
  expectVersion: VERSION,
};
const staging: SmokeOptions = {
  address: STAGING,
  expectVersion: VERSION,
  webhookSecret: env.GITHUB_WEBHOOK_SECRET,
};

/** Asks the Worker in the test pool. */
async function worker(url: string, init: RequestInit): Promise<Response> {
  const ctx = createExecutionContext();
  const res = await app.request(url, init, workerEnv, ctx);
  await waitOnExecutionContext(ctx);
  return res;
}

/** The Worker, except that `path` answers what `answer` does. */
function workerBut(
  path: string,
  answer: (init: RequestInit) => Response | null,
): typeof worker {
  return async (url, init) =>
    (new URL(url).pathname === path ? answer(init) : null) ??
    (await worker(url, init));
}

/** Runs the script's checks, recording what it asked and what passed. */
async function run(
  options: SmokeOptions,
  fetch = worker,
  newestMigration = NEWEST,
) {
  const asked: string[] = [];
  const passed: string[] = [];
  const waits: number[] = [];
  let error: unknown = null;
  try {
    await smoke(options, {
      newestMigration,
      pushBody,
      fetch: (url, init) => {
        const { host, pathname } = new URL(url);
        const event = new Headers(init.headers).get("x-github-event");
        asked.push(`${host}${pathname}${event === null ? "" : ` ${event}`}`);
        return fetch(url, init);
      },
      wait: (ms) => {
        waits.push(ms);
        return Promise.resolve();
      },
      passed: (check) => passed.push(check),
    });
  } catch (caught) {
    error = caught;
  }
  return { asked, passed, waits, error };
}

function expectFailure(error: unknown, message: RegExp): void {
  expect(error).toBeInstanceOf(CheckFailed);
  expect((error as CheckFailed).message).toMatch(message);
}

beforeEach(resetDb);

describe("smoke, without a webhook secret", () => {
  it("passes and sends no webhook", async () => {
    const { asked, passed, error } = await run(production);
    expect(error).toBeNull();
    expect(asked).toEqual([
      "shipped.rmsy.workers.dev/health",
      "shipped.rmsy.workers.dev/log",
    ]);
    expect(passed).toHaveLength(2);
  });

  it("fails when another version is answering, and checks no further", async () => {
    const { asked, passed, error } = await run({
      ...production,
      expectVersion: "another",
    });
    expectFailure(error, /^GET \/health: version .+ not another$/);
    expect(new Set(asked)).toEqual(
      new Set(["shipped.rmsy.workers.dev/health"]),
    );
    expect(passed).toEqual([]);
  });

  it("gives a new version time to answer", async () => {
    let old = 2;
    const { error, waits } = await run(
      production,
      workerBut("/health", () =>
        old-- > 0 ? Response.json({ code: "notFound" }, { status: 404 }) : null,
      ),
    );
    expect(error).toBeNull();
    expect(waits).toHaveLength(2);
  });

  it("fails when the newest migration isn't applied", async () => {
    const { error, waits } = await run(production, worker, "9999_next.sql");
    expectFailure(error, /^GET \/health: .+ not 9999_next\.sql$/);
    // Waiting won't apply it.
    expect(waits).toEqual([]);
  });

  it("passes when the schema is ahead, as after a reverted release", async () => {
    const { passed, error } = await run(production, worker, "0001_initial.sql");
    expect(error).toBeNull();
    expect(passed[0]).toContain(NEWEST);
  });

  it("says when no migration is applied", async () => {
    const { error } = await run(
      production,
      workerBut("/health", () =>
        Response.json({ version: VERSION, migration: null }),
      ),
    );
    expectFailure(error, /applied is none/);
  });

  it("fails when /health isn't there", async () => {
    const { error } = await run(
      production,
      workerBut("/health", () => new Response("nope", { status: 404 })),
    );
    expectFailure(error, /^GET \/health: answered 404 nope$/);
  });

  it("fails when nothing answers", async () => {
    const { error } = await run(production, () =>
      Promise.reject(
        new TypeError("fetch failed", { cause: new Error("ENOTFOUND") }),
      ),
    );
    expectFailure(
      error,
      /^GET \/health: no answer \(fetch failed: ENOTFOUND\)$/,
    );
  });

  it.each([
    ["the log answers", Response.json({ v: 1 })],
    ["another error", Response.json({ code: "badLinkKey" }, { status: 401 })],
    [
      "another status",
      Response.json({ code: "appCheckFailed" }, { status: 500 }),
    ],
  ])("fails when /log answers wrongly: %s", async (_, answer) => {
    const { passed, error } = await run(
      production,
      workerBut("/log", () => answer),
    );
    expectFailure(error, /^GET \/log without App Check: answered/);
    expect(passed).toHaveLength(1);
  });
});

describe("smoke, with a webhook secret", () => {
  it("passes, sending a signed ping and then a signed push", async () => {
    const { asked, passed, error } = await run(staging);
    expect(error).toBeNull();
    expect(asked).toEqual([
      "shipped-staging.rmsy.workers.dev/health",
      "shipped-staging.rmsy.workers.dev/log",
      "shipped-staging.rmsy.workers.dev/github/webhook ping",
      "shipped-staging.rmsy.workers.dev/github/webhook push",
    ]);
    expect(passed).toHaveLength(4);
  });

  it("fails at the ping when the secret is wrong, without showing it", async () => {
    const { asked, error } = await run({
      ...staging,
      webhookSecret: "not-the-secret",
    });
    expectFailure(error, /^a signed ping to POST \/github\/webhook: .*401/);
    expect((error as CheckFailed).message).not.toContain("not-the-secret");
    expect(asked).toHaveLength(3);
  });

  it("fails at the push when counting it fails", async () => {
    const { passed, error } = await run(
      staging,
      workerBut("/github/webhook", (init) =>
        new Headers(init.headers).get("x-github-event") === "push"
          ? Response.json({ code: "internal" }, { status: 500 })
          : null,
      ),
    );
    expectFailure(error, /^a signed push to POST \/github\/webhook: .*500/);
    expect(passed).toHaveLength(3);
  });
});

describe("readOptions", () => {
  const version = { expectVersion: VERSION };
  const secret = { ...version, webhookSecret: "s" };

  it("reads the address's origin, with or without a path", () => {
    expect(readOptions({ address: `${PRODUCTION}/`, ...version })).toEqual({
      address: PRODUCTION,
      expectVersion: VERSION,
      webhookSecret: undefined,
    });
  });

  it.each([STAGING, "http://localhost:8787"])(
    "takes a webhook secret for %s",
    (address) => {
      expect(readOptions({ address, ...secret })).toMatchObject({
        address,
        webhookSecret: "s",
      });
    },
  );

  it.each([
    PRODUCTION,
    "https://SHIPPED.rmsy.workers.dev/health",
    "https://shipped.rmsy.workers.dev.",
    "http://shipped.rmsy.workers.dev:80",
    // Another address of production: one version's preview.
    "https://0b1c2d3e-shipped.rmsy.workers.dev",
    "https://shipped-staging.rmsy.workers.dev@shipped.rmsy.workers.dev",
    "https://shipped.example",
  ])("refuses a webhook secret for %s", (address) => {
    expect(() => readOptions({ address, ...secret })).toThrow(UsageError);
    expect(() => readOptions({ address, ...secret })).toThrow(/staging only/);
  });

  it.each([
    ["no address", { ...version }],
    ["no scheme", { address: "shipped.rmsy.workers.dev", ...version }],
    ["another scheme", { address: "ftp://shipped", ...version }],
    ["no version", { address: STAGING }],
    ["an empty version", { address: STAGING, expectVersion: "" }],
    ["an empty secret", { address: STAGING, ...version, webhookSecret: "" }],
  ])("refuses %s", (_, args) => {
    expect(() => readOptions(args)).toThrow(UsageError);
  });

  it("allows staging's Worker and never production's (wrangler.toml)", () => {
    const names = JSON.parse(env.WRANGLER_ENVIRONMENTS) as Record<
      "production" | "staging",
      WranglerEnvironment
    >;
    const host = (e: WranglerEnvironment) => `${e.name}.rmsy.workers.dev`;
    expect(WEBHOOK_HOSTS).toContain(host(names.staging));
    expect(WEBHOOK_HOSTS).not.toContain(host(names.production));
  });
});
