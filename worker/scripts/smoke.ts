/**
 * Checks that a deployed Worker is the version just deployed, and that it
 * loads (#374):
 *
 *   node worker/scripts/smoke.ts <address> --expect-version <id> [--webhook-secret <secret>]
 *
 * It stops at the first check that fails, names it and exits 1; a mistake in
 * the arguments exits 2. `README.md`, "The smoke script", has the checks. Not
 * through pnpm, which prints the whole command, secret included, on a failure.
 *
 * Node runs this file as it is, by dropping the types, so it can import only
 * types from `src/`, whose imports name no extension. The tests run `smoke`
 * in workerd, so the modules only Node has are imported where they are used.
 */

import { createHmac } from "node:crypto";
import { z } from "zod";

import type { ErrorCode } from "../src/contract";
import type { Health } from "../src/health";

/**
 * The only hosts a signed webhook is ever sent to: staging, and a Worker on
 * this machine. A list of what is allowed, not of what is refused, because
 * production answers at more than one address (its version previews, and a
 * domain of its own later) and a made-up push there would reach real logs.
 */
export const WEBHOOK_HOSTS: readonly string[] = [
  "shipped-staging.rmsy.workers.dev",
  "localhost",
  "127.0.0.1",
];

/** How long one request may take. */
const TIMEOUT_MS = 10_000;

/** A new version takes a few seconds to answer everywhere, so `/health` is
 *  asked this many times, this far apart, before its version counts as wrong. */
const HEALTH_TRIES = 5;
const HEALTH_WAIT_MS = 3_000;

export interface SmokeOptions {
  /** The Worker's origin. */
  readonly address: string;
  readonly expectVersion: string;
  /** Staging only: also send a signed ping and a signed push. */
  readonly webhookSecret?: string | undefined;
}

export interface SmokeInputs {
  /** The newest file in `migrations/`. */
  readonly newestMigration: string;
  /** The body of the push to send, as GitHub would. */
  readonly pushBody: string;
  readonly fetch: (url: string, init: RequestInit) => Promise<Response>;
  readonly wait: (ms: number) => Promise<void>;
  /** Told each check that passes. */
  readonly passed: (check: string) => void;
}

/** The arguments are wrong, so nothing was sent. */
export class UsageError extends Error {}

/** A check failed. The message names it. */
export class CheckFailed extends Error {
  constructor(check: string, why: string) {
    super(`${check}: ${why}`);
  }
}

/** The arguments as options, or a UsageError. */
export function readOptions(args: {
  address?: string | undefined;
  expectVersion?: string | undefined;
  webhookSecret?: string | undefined;
}): SmokeOptions {
  const { address, expectVersion, webhookSecret } = args;
  if (!address) throw new UsageError("the Worker's address is missing");
  const url = parseUrl(address);
  if (url === null || !/^https?:$/.test(url.protocol)) {
    throw new UsageError(`not an http(s) address: ${address}`);
  }
  if (!expectVersion) throw new UsageError("--expect-version is missing");
  // An empty secret is a CI secret that isn't set: say so rather than leave
  // the webhook unchecked.
  if (webhookSecret === "") throw new UsageError("--webhook-secret is empty");
  if (webhookSecret !== undefined && !WEBHOOK_HOSTS.includes(url.hostname)) {
    throw new UsageError(
      `--webhook-secret is for staging only, not ${url.hostname}: ` +
        "a made-up push must never reach real users' logs",
    );
  }
  return { address: url.origin, expectVersion, webhookSecret };
}

function parseUrl(address: string): URL | null {
  try {
    return new URL(address);
  } catch {
    return null;
  }
}

/** Runs every check in order. Throws CheckFailed at the first that fails. */
export async function smoke(
  options: SmokeOptions,
  inputs: SmokeInputs,
): Promise<void> {
  const { webhookSecret } = options;
  await checkHealth(options, inputs);
  await checkAppCheck(options, inputs);
  if (webhookSecret === undefined) return;
  await checkWebhook(options, inputs, webhookSecret, {
    event: "ping",
    body: JSON.stringify({ zen: "smoke check", hook_id: 0 }),
  });
  await checkWebhook(options, inputs, webhookSecret, {
    event: "push",
    body: inputs.pushBody,
  });
}

const healthSchema = z.object({
  version: z.string(),
  migration: z.string().nullable(),
}) satisfies z.ZodType<Pick<Health, "version" | "migration">>;

async function checkHealth(
  options: SmokeOptions,
  inputs: SmokeInputs,
): Promise<void> {
  const check = "GET /health";
  const { expectVersion } = options;
  const { newestMigration } = inputs;

  /** The answer, once it comes from the expected version. */
  const attempt = async () => {
    const answer = await send(check, options, inputs, "/health", {});
    const health = healthSchema.safeParse(answer.json);
    if (answer.status !== 200 || !health.success) {
      throw new CheckFailed(check, `answered ${answer.shown}`);
    }
    if (health.data.version !== expectVersion) {
      throw new CheckFailed(
        check,
        `version ${health.data.version} is answering, not ${expectVersion}`,
      );
    }
    return health.data;
  };

  let health: z.infer<typeof healthSchema> | null = null;
  for (let tries = 1; health === null; tries++) {
    try {
      health = await attempt();
    } catch (error) {
      if (tries === HEALTH_TRIES) throw error;
      await inputs.wait(HEALTH_WAIT_MS);
    }
  }
  // A later one is right after a release is reverted: the schema stays ahead
  // of the code (docs/worker-release.md, "Rollback"). They are numbered.
  const { migration } = health;
  if (migration === null || migration < newestMigration) {
    throw new CheckFailed(
      check,
      `the newest migration applied is ${migration ?? "none"}, ` +
        `not ${newestMigration}`,
    );
  }
  inputs.passed(`${check}: version ${expectVersion}, ${migration}`);
}

/** The contract's error body (`contract/README.md`, "Errors"). */
const appCheckFailedSchema = z.object({
  code: z.literal("appCheckFailed" satisfies ErrorCode),
  message: z.string().optional(),
});

async function checkAppCheck(
  options: SmokeOptions,
  inputs: SmokeInputs,
): Promise<void> {
  const check = "GET /log without App Check";
  const answer = await send(check, options, inputs, "/log", {});
  if (
    answer.status !== 401 ||
    !appCheckFailedSchema.safeParse(answer.json).success
  ) {
    throw new CheckFailed(
      check,
      `answered ${answer.shown}, not 401 with appCheckFailed`,
    );
  }
  inputs.passed(`${check}: 401 appCheckFailed`);
}

async function checkWebhook(
  options: SmokeOptions,
  inputs: SmokeInputs,
  secret: string,
  delivery: { event: string; body: string },
): Promise<void> {
  const check = `a signed ${delivery.event} to POST /github/webhook`;
  const answer = await send(check, options, inputs, "/github/webhook", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      "x-github-event": delivery.event,
      "x-github-delivery": `smoke-${crypto.randomUUID()}`,
      "x-hub-signature-256": sign(delivery.body, secret),
    },
    body: delivery.body,
  });
  if (answer.status !== 200) {
    throw new CheckFailed(check, `answered ${answer.shown}, not 200`);
  }
  inputs.passed(`${check}: 200`);
}

/** Sends one request. A redirect is not followed: it is a wrong answer. */
async function send(
  check: string,
  options: SmokeOptions,
  inputs: SmokeInputs,
  path: string,
  init: RequestInit,
): Promise<{ status: number; json: unknown; shown: string }> {
  try {
    const res = await inputs.fetch(`${options.address}${path}`, {
      ...init,
      redirect: "manual",
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const text = await res.text();
    return {
      status: res.status,
      json: parseJson(text),
      shown: `${res.status} ${text.slice(0, 200)}`.trim(),
    };
  } catch (error) {
    throw new CheckFailed(check, `no answer (${describe(error)})`);
  }
}

function parseJson(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return undefined;
  }
}

/** Node's fetch says only "fetch failed"; the reason is its cause. */
function describe(error: unknown): string {
  if (!(error instanceof Error)) return String(error);
  return error.cause instanceof Error
    ? `${error.message}: ${error.cause.message}`
    : error.message;
}

/** The body's `X-Hub-Signature-256`, as GitHub signs it. */
function sign(body: string, secret: string): string {
  return `sha256=${createHmac("sha256", secret).update(body).digest("hex")}`;
}

const USAGE =
  "usage: node worker/scripts/smoke.ts <address> --expect-version <id> " +
  "[--webhook-secret <secret>]";

async function main(): Promise<void> {
  const { readdir, readFile } = await import("node:fs/promises");
  try {
    const { values, positionals } = await readArguments();
    if (positionals.length > 1) {
      throw new UsageError(`unexpected argument: ${positionals[1]}`);
    }
    const options = readOptions({
      address: positionals[0],
      expectVersion: values["expect-version"],
      webhookSecret: values["webhook-secret"],
    });

    const worker = new URL("../", import.meta.url);
    const newestMigration = (await readdir(new URL("migrations/", worker)))
      .filter((name) => name.endsWith(".sql"))
      .sort()
      .at(-1);
    if (newestMigration === undefined) throw new Error("no migrations found");

    await smoke(options, {
      newestMigration,
      pushBody: await readFile(
        new URL(
          "../contract/fixtures/github/push/squash-merged-to-main.json",
          worker,
        ),
        "utf8",
      ),
      fetch,
      wait: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
      passed: (check) => console.log(`ok      ${check}`),
    });
  } catch (error) {
    if (error instanceof UsageError) {
      console.error(`${error.message}\n${USAGE}`);
      process.exitCode = 2;
    } else if (error instanceof CheckFailed) {
      console.error(`FAILED  ${error.message}`);
      process.exitCode = 1;
    } else {
      throw error;
    }
  }
}

async function readArguments() {
  const { parseArgs } = await import("node:util");
  try {
    return parseArgs({
      allowPositionals: true,
      options: {
        "expect-version": { type: "string" },
        "webhook-secret": { type: "string" },
      },
    });
  } catch (error) {
    throw new UsageError(describe(error));
  }
}

/** Whether Node was started with this file, rather than a test importing it.
 *  Through the real path, because `import.meta.url` is one: a mismatch would
 *  check nothing and exit 0. */
async function isMain(): Promise<boolean> {
  const started = globalThis.process?.argv?.[1];
  if (!started || !import.meta.url.startsWith("file:")) return false;
  const { realpath } = await import("node:fs/promises");
  const { fileURLToPath } = await import("node:url");
  return (
    (await realpath(started).catch(() => started)) ===
    fileURLToPath(import.meta.url)
  );
}

if (await isMain()) await main();
