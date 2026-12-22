import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../src/index";
import { APNS_HOSTS, _resetApnsJwtCache } from "../src/apns";
import { _resetJwksCacheForTests } from "../src/app-check";
import {
  PUSH_PAYLOAD_KEY,
  pushPayloadSchema,
  type PushPayload,
} from "../src/contract";
import { emailHash } from "../src/email-hash";
import type { Env } from "../src/env";
import { unixNow } from "../src/errors";
import { LOG_DAYS, PENDING_SQUASH, readLog } from "../src/log";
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
import squashPushFixture from "../../contract/fixtures/github/push/squash-merged-to-main.json";
import squashPrFixture from "../../contract/fixtures/github/pull_request/closed-squash-merged.json";
import branchDeletedFixture from "../../contract/fixtures/github/push/branch-deleted.json";
import installationCreatedFixture from "../../contract/fixtures/github/installation/created.json";

const EMAIL_KEY = "an-email-hash-key-for-tests-only-0123456789";
let workerEnv: Env = env;

let handle: FetchMockHandle | null = null;

beforeEach(async () => {
  await resetDb();
  _resetApnsJwtCache();
  _resetJwksCacheForTests();
  installP8IntoEnv(await makeTestP8());
  workerEnv = { ...env, EMAIL_HASH_KEY: EMAIL_KEY };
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

// --- The fixtures' people and places (contract/fixtures/github/README.md) ----

const OCTO = 5550001;
const MONA = 5550002;
const OCTO_WORK = 5550003;
const INSTALLATION = 70000002;
const REPO = "octo-shipper/hello-world";
const SQUASH_ID = "f77695ae7ad3";

type Json = Record<string, unknown>;
const clone = <T>(v: T): T => JSON.parse(JSON.stringify(v)) as T;
const sha = (n: number) => n.toString(16).padStart(12, "0").padEnd(40, "c");
const id12 = (n: number) => sha(n).slice(0, 12);

async function seedAccount(
  id: number,
  login: string,
  opts: { installations?: number[]; emails?: string[] } = {},
): Promise<void> {
  const now = unixNow();
  await env.DB.prepare(
    `INSERT INTO accounts (id, login, state, created_at, updated_at)
     VALUES (?1, ?2, 'active', ?3, ?3)`,
  )
    .bind(id, login, now)
    .run();
  for (const installation of opts.installations ?? [INSTALLATION]) {
    await env.DB.prepare(
      `INSERT INTO account_installations (account_id, installation_id) VALUES (?1, ?2)`,
    )
      .bind(id, installation)
      .run();
  }
  for (const email of opts.emails ?? []) {
    await env.DB.prepare(
      `INSERT INTO account_emails (account_id, email_hash) VALUES (?1, ?2)`,
    )
      .bind(id, await emailHash(EMAIL_KEY, email))
      .run();
  }
}

/** A device hearing `accounts`; its push token is returned. */
async function seedDevice(n: number, accounts: number[]): Promise<string> {
  const token = n.toString(16).padStart(64, "d");
  const deviceId = `00000000-0000-4000-8000-${n.toString().padStart(12, "0")}`;
  await env.DB.prepare(
    `INSERT INTO devices (device_id, push_token, environment, created_at, updated_at)
     VALUES (?1, ?2, 'production', 1, 1)`,
  )
    .bind(deviceId, token)
    .run();
  for (const account of accounts) {
    await env.DB.prepare(
      `INSERT INTO device_accounts (device_id, account_id) VALUES (?1, ?2)`,
    )
      .bind(deviceId, account)
      .run();
  }
  return token;
}

interface Sent {
  readonly token: string;
  readonly payload: PushPayload;
}

/** Apple takes every push; answers what each device was sent. */
function mockApns(): () => Sent[] {
  handle = mockFetch(
    appCheckJwksHandler(() => new Response(null, { status: 200 })),
  );
  return () =>
    (handle?.calls ?? [])
      .filter((c) => c.url.startsWith(APNS_HOSTS.production))
      .map((c) => {
        const body = JSON.parse(c.body ?? "{}") as Json;
        expect(body.aps).toEqual({ "content-available": 1 });
        const payload = pushPayloadSchema.parse(body[PUSH_PAYLOAD_KEY]);
        return { token: c.url.split("/").at(-1) ?? "", payload };
      });
}

async function deliver(
  event: string,
  body: unknown,
  opts: { signature?: string; raw?: string } = {},
): Promise<Response> {
  const raw = opts.raw ?? JSON.stringify(body);
  const ctx = executionCtx();
  const res = await app.request(
    "http://worker.test/github/webhook",
    {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-github-event": event,
        "x-github-delivery": crypto.randomUUID(),
        "x-hub-signature-256":
          opts.signature ?? (await signWebhook(raw, env.GITHUB_WEBHOOK_SECRET)),
      },
      body: raw,
    },
    workerEnv,
    ctx,
  );
  await ctx.drain();
  return res;
}

interface PushCommit {
  id: string;
  distinct?: boolean;
  message?: string;
  email?: string;
  username?: string | null;
}

/** A push delivery shaped like the recorded one, with these commits. */
function pushBody(
  commits: PushCommit[],
  over: {
    ref?: string;
    sender?: Json;
    deleted?: boolean;
    forced?: boolean;
  } = {},
): Json {
  const body = clone(squashPushFixture) as unknown as Json;
  body.ref = over.ref ?? "refs/heads/main";
  if (over.sender) body.sender = { ...(body.sender as Json), ...over.sender };
  if (over.deleted !== undefined) body.deleted = over.deleted;
  if (over.forced !== undefined) body.forced = over.forced;
  body.commits = commits.map((c) => ({
    id: c.id,
    tree_id: sha(999),
    distinct: c.distinct ?? true,
    message: c.message ?? "Ship it",
    timestamp: "2026-12-16T12:48:32-06:00",
    author: {
      name: "Someone",
      email: c.email ?? "octo-shipper@example.com",
      ...(c.username === null
        ? {}
        : { username: c.username ?? "octo-shipper" }),
    },
    committer: {
      name: "GitHub",
      email: "noreply@github.com",
      username: "web-flow",
    },
    added: [],
    removed: [],
    modified: [],
  }));
  return body;
}

/** A pushed record as the log holds it: without its message line. */
function withoutMessage(record: PushPayload["commits"][number] | undefined) {
  if (record === undefined) throw new Error("no record");
  const { message: _message, ...rest } = record;
  return rest;
}

async function logFor(accounts: number[]) {
  return readLog(env.DB, {
    accountIds: accounts,
    now: unixNow() + 1,
  });
}

async function rowCount(): Promise<number> {
  const row = await env.DB.prepare(
    `SELECT count(*) AS n FROM commit_log`,
  ).first<{ n: number }>();
  return row?.n ?? 0;
}

describe("POST /github/webhook: the gate", () => {
  it("rejects a bad signature with 401 and writes nothing", async () => {
    await seedAccount(OCTO, "octo-shipper");
    const sent = mockApns();
    const res = await deliver("push", pushBody([{ id: sha(1) }]), {
      signature: "sha256=" + "de".repeat(32),
    });
    expect(res.status).toBe(401);
    expect(await rowCount()).toBe(0);
    expect(sent()).toEqual([]);
  });

  it("rejects a missing signature with 401", async () => {
    const raw = JSON.stringify(pushBody([{ id: sha(1) }]));
    const res = await app.request(
      "http://worker.test/github/webhook",
      {
        method: "POST",
        headers: { "x-github-event": "push", "x-github-delivery": "d" },
        body: raw,
      },
      workerEnv,
      executionCtx(),
    );
    expect(res.status).toBe(401);
  });

  it("returns 400 when required GitHub headers are missing", async () => {
    const raw = JSON.stringify(pushBody([{ id: sha(1) }]));
    const res = await app.request(
      "http://worker.test/github/webhook",
      {
        method: "POST",
        headers: {
          "x-hub-signature-256": await signWebhook(
            raw,
            env.GITHUB_WEBHOOK_SECRET,
          ),
        },
        body: raw,
      },
      workerEnv,
      executionCtx(),
    );
    expect(res.status).toBe(400);
  });

  it("returns 400 for a signed body that fails validation", async () => {
    await seedAccount(OCTO, "octo-shipper");
    const body = pushBody([{ id: "not-a-sha" }]);
    expect((await deliver("push", body)).status).toBe(400);
    expect((await deliver("push", null, { raw: "{not json" })).status).toBe(
      400,
    );
    const pr = clone(squashPrFixture) as unknown as Json;
    delete (pr.pull_request as Json).commits;
    expect((await deliver("pull_request", pr)).status).toBe(400);
    expect(await rowCount()).toBe(0);
  });

  it("acks ping and events it doesn't count", async () => {
    const sent = mockApns();
    expect(
      (await deliver("ping", { zen: "Keep it logically awesome." })).status,
    ).toBe(200);
    expect(
      (await deliver("installation", installationCreatedFixture)).status,
    ).toBe(200);
    const opened = {
      ...(clone(squashPrFixture) as unknown as Json),
      action: "opened",
    };
    expect((await deliver("pull_request", opened)).status).toBe(200);
    expect(sent()).toEqual([]);
  });
});

describe("POST /github/webhook: who a commit counts for", () => {
  it("counts the author, writes the log and pushes the same record to their devices", async () => {
    await seedAccount(OCTO, "octo-shipper");
    const phone = await seedDevice(1, [OCTO]);
    const sent = mockApns();
    const before = unixNow();

    const res = await deliver(
      "push",
      pushBody([{ id: sha(1), message: "Ship it\n\nBody" }]),
    );
    expect(res.status).toBe(200);

    const [push] = sent();
    expect(push?.token).toBe(phone);
    expect(push?.payload.more).toBe(false);
    const record = push?.payload.commits[0];
    expect(record).toMatchObject({
      id: id12(1),
      repo: REPO,
      branch: "main",
      defaultBranch: "main",
      weight: 1,
      squash: false,
      accounts: [OCTO],
      coAuthors: [],
      message: "Ship it",
    });
    expect(record?.receivedAt).toBeGreaterThanOrEqual(before);
    expect(record?.landedAt).toBe(record?.receivedAt);

    expect(await logFor([OCTO])).toEqual([withoutMessage(record)]);
  });

  it("never writes the message line to the database", async () => {
    await seedAccount(OCTO, "octo-shipper");
    mockApns();
    await deliver("push", pushBody([{ id: sha(1), message: "A secret plan" }]));
    const dump = JSON.stringify(
      (await env.DB.prepare(`SELECT * FROM commit_log`).all()).results,
    );
    expect(dump).not.toContain("secret");
  });

  it("names co-authors by no-reply address and by verified email, never the author", async () => {
    await seedAccount(OCTO, "octo-shipper", {
      emails: ["octo-shipper@example.com"],
    });
    await seedAccount(MONA, "mona-pair", { emails: ["mona@example.com"] });
    await seedAccount(OCTO_WORK, "octo-work");
    const octoPhone = await seedDevice(1, [OCTO]);
    const monaPhone = await seedDevice(2, [MONA]);
    const workPhone = await seedDevice(3, [OCTO_WORK]);
    const sent = mockApns();

    const message = [
      "Pair on the greeting",
      "",
      "Co-authored-by: Octo <octo-shipper@example.com>",
      "Co-authored-by: Mona <Mona@Example.com>",
      "Co-authored-by: Work <5550003+octo-work@users.noreply.github.com>",
    ].join("\n");
    await deliver("push", pushBody([{ id: sha(1), message }]));

    const byToken = new Map(sent().map((s) => [s.token, s.payload.commits[0]]));
    expect(byToken.get(octoPhone)).toMatchObject({
      accounts: [OCTO],
      coAuthors: [],
    });
    expect(byToken.get(monaPhone)).toMatchObject({
      accounts: [MONA],
      coAuthors: [MONA],
    });
    expect(byToken.get(workPhone)).toMatchObject({
      accounts: [OCTO_WORK],
      coAuthors: [OCTO_WORK],
    });
    const [logged] = await logFor([OCTO, MONA, OCTO_WORK]);
    expect(logged).toMatchObject({
      accounts: [OCTO, MONA, OCTO_WORK],
      coAuthors: [MONA, OCTO_WORK],
    });
  });

  it("still matches a renamed account", async () => {
    // Connected as octo-old; GitHub now calls it octo-shipper.
    await seedAccount(OCTO, "octo-old");
    const phone = await seedDevice(1, [OCTO]);
    const sent = mockApns();
    await deliver("push", pushBody([{ id: sha(1) }]));
    expect(sent().map((s) => s.token)).toEqual([phone]);
  });

  it("matches an author who isn't the pusher by verified email", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedAccount(MONA, "mona-pair", { emails: ["mona@example.com"] });
    mockApns();
    await deliver(
      "push",
      pushBody([
        { id: sha(1), email: "mona@example.com", username: "mona-renamed" },
      ]),
    );
    expect(await logFor([OCTO, MONA])).toMatchObject([
      { accounts: [MONA], coAuthors: [] },
    ]);
  });

  it("tells the pusher's devices about commits whose email matches no account, without storing it", async () => {
    await seedAccount(OCTO, "octo-shipper");
    const phone = await seedDevice(1, [OCTO]);
    const sent = mockApns();
    await deliver(
      "push",
      pushBody(
        [
          { id: sha(1), email: "dev@laptop.local", username: null },
          { id: sha(2), email: "dev@laptop.local", username: null },
          { id: sha(3) },
        ],
        { ref: "refs/heads/wip" },
      ),
    );
    const [push] = sent();
    expect(push?.token).toBe(phone);
    expect(push?.payload.uncounted).toEqual({
      account: OCTO,
      count: 2,
      emails: ["dev@laptop.local"],
    });
    expect(push?.payload.commits.map((c) => c.id)).toEqual([id12(3)]);
    const dump = JSON.stringify(
      (await env.DB.prepare(`SELECT * FROM commit_log`).all()).results,
    );
    expect(dump).not.toContain("laptop");
  });

  it("considers only accounts whose installations include the push's", async () => {
    await seedAccount(OCTO, "octo-shipper", { installations: [70000099] });
    await seedDevice(1, [OCTO]);
    const sent = mockApns();
    await deliver("push", pushBody([{ id: sha(1) }]));
    expect(sent()).toEqual([]);
    expect(await rowCount()).toBe(0);
  });

  it("sends a commit seen under two linked accounts of one user once to each device", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedAccount(OCTO_WORK, "octo-work", {
      emails: ["octo@work.example"],
    });
    const both = await seedDevice(1, [OCTO, OCTO_WORK]);
    const workOnly = await seedDevice(2, [OCTO_WORK]);
    const sent = mockApns();
    await deliver(
      "push",
      pushBody([
        { id: sha(1), message: "x\n\nCo-authored-by: W <octo@work.example>" },
      ]),
    );
    const pushes = sent();
    expect(pushes.map((s) => s.token).sort()).toEqual([both, workOnly].sort());
    const toBoth = pushes.find((s) => s.token === both)?.payload;
    expect(toBoth?.commits).toHaveLength(1);
    expect(toBoth?.commits[0]).toMatchObject({
      accounts: [OCTO, OCTO_WORK],
      coAuthors: [OCTO_WORK],
    });
    expect(
      pushes.find((s) => s.token === workOnly)?.payload.commits[0],
    ).toMatchObject({
      accounts: [OCTO_WORK],
      coAuthors: [OCTO_WORK],
    });
  });
});

describe("POST /github/webhook: many accounts", () => {
  it("reaches devices however many accounts a delivery counts for", async () => {
    const ids = Array.from({ length: 120 }, (_, i) => 6_000_001 + i);
    for (const id of ids) await seedAccount(id, `user-${id}`);
    const first = ids[0] ?? 0;
    const last = ids[119] ?? 0;
    const both = await seedDevice(1, [first, last]);
    const lastOnly = await seedDevice(2, [last]);
    const sent = mockApns();
    const message = [
      "Everyone pairs",
      "",
      ...ids.map(
        (id) => `Co-authored-by: U <${id}+user-${id}@users.noreply.github.com>`,
      ),
    ].join("\n");
    await deliver(
      "push",
      pushBody([{ id: sha(1), message, email: "x@y", username: null }]),
    );
    const pushes = sent();
    expect(pushes.map((p) => p.token).sort()).toEqual([both, lastOnly].sort());
    expect(
      pushes.find((p) => p.token === both)?.payload.commits[0]?.accounts,
    ).toEqual([first, last]);
  });

  it("accepts a commit whose author email GitHub sent as null", async () => {
    await seedAccount(OCTO, "octo-shipper");
    mockApns();
    const body = pushBody([{ id: sha(1) }, { id: sha(2) }]);
    const commits = body.commits as Json[];
    if (commits[0]) commits[0].author = { name: "N", email: null };
    expect((await deliver("push", body)).status).toBe(200);
    expect((await logFor([OCTO])).map((c) => c.id)).toEqual([id12(2)]);
  });
});

describe("POST /github/webhook: branches", () => {
  it("counts a commit on its branch, then sends it again when it lands on the default branch", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedDevice(1, [OCTO]);
    const sent = mockApns();

    await deliver(
      "push",
      pushBody([{ id: sha(1) }], { ref: "refs/heads/feature" }),
    );
    const [first] = sent();
    const onBranch = first?.payload.commits[0];
    expect(onBranch).toMatchObject({
      branch: "feature",
      defaultBranch: "main",
    });
    expect(onBranch).not.toHaveProperty("landedAt");

    // Pushed to a second branch: not counted again.
    await deliver(
      "push",
      pushBody([{ id: sha(1), distinct: false }], { ref: "refs/heads/other" }),
    );
    expect(sent()).toHaveLength(1);

    // Merged: one default-branch arrival, keeping its first arrival.
    await new Promise((r) => setTimeout(r, 1100));
    await deliver(
      "push",
      pushBody([{ id: sha(1), distinct: false }, { id: sha(2) }]),
    );
    const landed = sent()[1]?.payload.commits.find((c) => c.id === id12(1));
    expect(landed).toMatchObject({
      branch: "feature",
      receivedAt: onBranch?.receivedAt,
    });
    expect(landed?.landedAt).toBeGreaterThan(onBranch?.receivedAt ?? Infinity);

    const log = await logFor([OCTO]);
    expect(log).toHaveLength(2);
    expect(log.find((c) => c.id === id12(1))).toEqual(withoutMessage(landed));
  });

  it("counts nothing for bot pushes, deleted branches, tags or force pushes with no new commits", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedDevice(1, [OCTO]);
    const sent = mockApns();
    const pushes = [
      pushBody([{ id: sha(1) }], {
        sender: { login: "renovate[bot]", id: 49699333, type: "Bot" },
      }),
      branchDeletedFixture,
      pushBody([{ id: sha(2) }], { ref: "refs/tags/v1.0" }),
      pushBody([], { forced: true }),
    ];
    for (const body of pushes) {
      expect((await deliver("push", body)).status).toBe(200);
    }
    expect(sent()).toEqual([]);
    expect(await rowCount()).toBe(0);
  });

  it("counts the new commits of a force push", async () => {
    await seedAccount(OCTO, "octo-shipper");
    mockApns();
    await deliver(
      "push",
      pushBody([{ id: sha(7) }], { ref: "refs/heads/feature", forced: true }),
    );
    expect(await logFor([OCTO])).toMatchObject([{ id: id12(7) }]);
  });

  it("keeps a push of 50 commits under 4 KB and says to catch up", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedDevice(1, [OCTO]);
    const sent = mockApns();
    const commits = Array.from({ length: 50 }, (_, i) => ({
      id: sha(i + 1),
      message: `Commit number ${i + 1} with a reasonably long first line, as people write`,
    }));
    await deliver("push", pushBody(commits, { ref: "refs/heads/feature" }));
    const [push] = sent();
    expect(push?.payload.more).toBe(true);
    expect(push?.payload.commits.length).toBeGreaterThan(0);
    expect(push?.payload.commits[0]?.id).toBe(id12(1));
    const call = handle?.calls.find((c) =>
      c.url.startsWith(APNS_HOSTS.production),
    );
    expect(
      new TextEncoder().encode(call?.body ?? "").length,
    ).toBeLessThanOrEqual(4096);
    expect(await logFor([OCTO])).toHaveLength(50);
  });
});

describe("POST /github/webhook: squash merges", () => {
  async function seedOctoAndMona() {
    await seedAccount(OCTO, "octo-shipper");
    await seedAccount(MONA, "mona-pair", { emails: ["mona-pair@example.com"] });
    return {
      octo: await seedDevice(1, [OCTO]),
      mona: await seedDevice(2, [MONA]),
    };
  }

  it("credits the pull request's commit count when the pull request comes first, as recorded", async () => {
    const { octo, mona } = await seedOctoAndMona();
    const sent = mockApns();

    await deliver("pull_request", squashPrFixture);
    expect(sent()).toEqual([]);
    expect(await logFor([OCTO, MONA])).toEqual([]);

    await deliver("push", squashPushFixture);
    const pushes = sent();
    expect(pushes.map((s) => s.token).sort()).toEqual([octo, mona].sort());
    const toOcto = pushes.find((s) => s.token === octo)?.payload.commits[0];
    expect(toOcto).toMatchObject({
      id: SQUASH_ID,
      weight: 5,
      squash: true,
      accounts: [OCTO],
      coAuthors: [],
      message: "Greet the user by name (#12)",
    });
    expect(
      pushes.find((s) => s.token === mona)?.payload.commits[0],
    ).toMatchObject({
      weight: 5,
      squash: true,
      accounts: [MONA],
      coAuthors: [MONA],
    });
    expect(await logFor([OCTO, MONA])).toMatchObject([
      {
        id: SQUASH_ID,
        weight: 5,
        squash: true,
        accounts: [OCTO, MONA],
        coAuthors: [MONA],
      },
    ]);
  });

  it("raises the weight and sends it again when the push comes first", async () => {
    const { octo, mona } = await seedOctoAndMona();
    const sent = mockApns();

    await deliver("push", squashPushFixture);
    expect(sent().map((s) => s.payload.commits[0]?.weight)).toEqual([1, 1]);

    await deliver("pull_request", squashPrFixture);
    const again = sent().slice(2);
    expect(again.map((s) => s.token).sort()).toEqual([octo, mona].sort());
    for (const s of again) {
      expect(s.payload.commits[0]).toMatchObject({
        id: SQUASH_ID,
        weight: 5,
        squash: true,
      });
      expect(s.payload.commits[0]).not.toHaveProperty("message");
    }
    expect(await logFor([OCTO, MONA])).toMatchObject([
      {
        id: SQUASH_ID,
        weight: 5,
        squash: true,
        accounts: [OCTO, MONA],
        coAuthors: [MONA],
      },
    ]);
  });

  it("credits the pull request's author even when the squash commit names someone else", async () => {
    await seedAccount(OCTO, "octo-shipper");
    const phone = await seedDevice(1, [OCTO]);
    const sent = mockApns();
    await deliver("pull_request", squashPrFixture);
    const push = clone(squashPushFixture);
    push.commits = push.commits.map((c) => ({
      ...c,
      author: {
        name: "M",
        email: "mona-pair@example.com",
        date: "",
        username: "mona-pair",
      },
    }));
    push.sender = { ...push.sender, login: "mona-pair", id: MONA };
    await deliver("push", push);
    expect(
      sent().find((s) => s.token === phone)?.payload.commits[0],
    ).toMatchObject({
      id: SQUASH_ID,
      weight: 5,
      accounts: [OCTO],
      coAuthors: [],
    });
  });

  it("gives a merge commit or rebase no pull request weight", async () => {
    await seedOctoAndMona();
    mockApns();
    // The pull request first, then a push that brings more than its merge commit.
    await deliver("pull_request", squashPrFixture);
    await deliver(
      "push",
      pushBody([
        { id: sha(1) },
        { id: "f77695ae7ad3ec2fa6e918b510913320e4ad7ea5" },
      ]),
    );
    expect(await logFor([OCTO])).toMatchObject([
      { id: id12(1), weight: 1, squash: false },
      { id: SQUASH_ID, weight: 1, squash: false },
    ]);
    const pending = await env.DB.prepare(
      `SELECT count(*) AS n FROM commit_log WHERE received_at = ?1`,
    )
      .bind(PENDING_SQUASH)
      .first<{ n: number }>();
    expect(pending?.n).toBe(0);

    // The push first, then the pull request: no raise either.
    await resetDb();
    await seedOctoAndMona();
    await deliver(
      "push",
      pushBody([
        { id: sha(1) },
        { id: "f77695ae7ad3ec2fa6e918b510913320e4ad7ea5" },
      ]),
    );
    await deliver("pull_request", squashPrFixture);
    expect(await logFor([OCTO])).toMatchObject([
      { id: id12(1), weight: 1 },
      { id: SQUASH_ID, weight: 1, squash: false },
    ]);
  });

  it("ignores a pull request of one commit, unmerged, or by someone not linked", async () => {
    await seedAccount(MONA, "mona-pair");
    const sent = mockApns();
    const one = clone(squashPrFixture);
    one.pull_request.commits = 1;
    const unmerged = clone(squashPrFixture);
    unmerged.pull_request.merged = false;
    for (const pr of [squashPrFixture, one, unmerged]) {
      expect((await deliver("pull_request", pr)).status).toBe(200);
    }
    expect(await rowCount()).toBe(0);
    expect(sent()).toEqual([]);
  });
});

describe("POST /github/webhook: the merge queue", () => {
  const queue = { login: "github-merge-queue[bot]", id: 9919, type: "Bot" };
  const queueBranch = "refs/heads/gh-readonly-queue/main/pr-12-f77695ae";

  it("marks a commit logged from its branch as landed", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedDevice(1, [OCTO]);
    const sent = mockApns();
    await deliver(
      "push",
      pushBody([{ id: sha(1) }], { ref: "refs/heads/feature" }),
    );
    const first = sent()[0]?.payload.commits[0];

    await deliver(
      "push",
      pushBody([{ id: sha(1), distinct: false }], {
        ref: queueBranch,
        sender: queue,
      }),
    );
    expect(sent()).toHaveLength(1);

    await deliver(
      "push",
      pushBody(
        [
          { id: sha(1), distinct: false },
          { id: sha(2), distinct: false },
        ],
        {
          sender: queue,
        },
      ),
    );
    const landed = sent()[1]?.payload.commits;
    expect(landed?.map((c) => c.id)).toEqual([id12(1), id12(2)]);
    expect(landed?.[0]).toMatchObject({
      branch: "feature",
      receivedAt: first?.receivedAt,
      accounts: [OCTO],
    });
    expect(landed?.[0]?.landedAt).toBeDefined();
  });

  it("credits a squash merge through the queue in either order", async () => {
    for (const prFirst of [true, false]) {
      handle?.restore();
      await resetDb();
      await seedAccount(OCTO, "octo-shipper");
      const phone = await seedDevice(1, [OCTO]);
      const sent = mockApns();
      const squash = clone(squashPushFixture) as unknown as Json;
      squash.sender = { ...(squash.sender as Json), ...queue };
      for (const c of squash.commits as Json[]) c.distinct = false;
      const queued = { ...clone(squash), ref: queueBranch };

      if (prFirst) await deliver("pull_request", squashPrFixture);
      await deliver("push", queued);
      await deliver("push", squash);
      if (!prFirst) await deliver("pull_request", squashPrFixture);

      const last = sent()
        .filter((s) => s.token === phone)
        .at(-1);
      expect(last?.payload.commits[0]).toMatchObject({
        id: SQUASH_ID,
        weight: 5,
        squash: true,
        accounts: [OCTO],
      });
      expect(await logFor([OCTO])).toMatchObject([
        { id: SQUASH_ID, weight: 5 },
      ]);
    }
  });
});

describe("POST /github/webhook: other bots on the default branch", () => {
  /** The recorded squash merge, pushed by `login`. */
  const squashBy = (login: string) => {
    const push = clone(squashPushFixture) as unknown as Json;
    push.sender = { ...(push.sender as Json), login, id: 9920, type: "Bot" };
    return push;
  };

  it("counts any bot's squash merge of a pull request for its author", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedDevice(1, [OCTO]);
    const sent = mockApns();

    await deliver("pull_request", squashPrFixture);
    await deliver("push", squashBy("acme-merger[bot]"));

    expect(sent()).toHaveLength(1);
    const commit = sent()[0]?.payload.commits[0];
    expect(commit).toMatchObject({
      id: SQUASH_ID,
      branch: "main",
      weight: 5,
      squash: true,
      accounts: [OCTO],
      message: "Greet the user by name (#12)",
    });
    expect(commit?.landedAt).toBe(commit?.receivedAt);
    expect(await logFor([OCTO])).toEqual([withoutMessage(commit)]);

    // Redelivered: already counted.
    await deliver("push", squashBy("acme-merger[bot]"));
    expect(sent()).toHaveLength(1);
    expect(await logFor([OCTO])).toHaveLength(1);
  });

  it("counts nothing for a bot's commit no merged pull request named", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedAccount(MONA, "mona-pair", { emails: ["mona-pair@example.com"] });
    await seedDevice(1, [OCTO, MONA]);
    const sent = mockApns();
    // Its author and co-authors are linked, but only the bot vouches for it.
    await deliver("push", squashBy("mergify[bot]"));
    expect(sent()).toEqual([]);
    expect(await rowCount()).toBe(0);
  });

  it("counts nothing for a bot's own commit while a pull request waits for its push", async () => {
    await seedAccount(OCTO, "octo-shipper");
    await seedDevice(1, [OCTO]);
    const sent = mockApns();
    await deliver("pull_request", squashPrFixture);
    await deliver(
      "push",
      pushBody([{ id: sha(1) }], {
        sender: { login: "renovate[bot]", id: 49699333, type: "Bot" },
      }),
    );
    expect(sent()).toEqual([]);
    expect(await logFor([OCTO])).toEqual([]);
    // The pull request is still there for the push that brings it.
    await deliver("push", squashBy("kodiakhq[bot]"));
    expect(await logFor([OCTO])).toMatchObject([{ id: SQUASH_ID, weight: 5 }]);
  });
});

describe("the daily job", () => {
  it("prunes rows outside the 7-day window and keeps the rest", async () => {
    await seedAccount(OCTO, "octo-shipper");
    const now = unixNow();
    const old = now - LOG_DAYS * 86400 - 60;
    const row = (
      id: string,
      receivedAt: number,
      landedAt: number | null,
      writtenAt: number,
    ) =>
      env.DB.prepare(
        `INSERT INTO commit_log (account_id, commit_id, repo, branch, default_branch,
           received_at, landed_at, weight, squash, co_author, written_at)
         VALUES (?1, ?2, ?3, 'feature', 'main', ?4, ?5, 1, 0, 0, ?6)`,
      ).bind(OCTO, id, REPO, receivedAt, landedAt, writtenAt);
    await env.DB.batch([
      row(id12(1), old, null, old), // gone
      row(id12(2), old, now - 60, now - 60), // pushed long ago, landed today: kept
      row(id12(3), now - 60, null, now - 60), // kept
      row(id12(4), PENDING_SQUASH, null, old), // an unclaimed squash: gone
      row(id12(5), PENDING_SQUASH, null, now - 60), // a recent one: kept
    ]);

    await app.scheduled(
      {
        cron: "17 9 * * *",
        scheduledTime: Date.now(),
        noRetry: () => undefined,
      },
      workerEnv,
    );

    const { results } = await env.DB.prepare(
      `SELECT commit_id FROM commit_log ORDER BY commit_id`,
    ).all<{ commit_id: string }>();
    expect(results.map((r) => r.commit_id)).toEqual([
      id12(2),
      id12(3),
      id12(5),
    ]);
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

  it("answers a missing App Check token with appCheckFailed", async () => {
    const res = await app.request(
      "http://worker.test/oauth/exchange",
      {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ code: "abc" }),
      },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "missing",
    });
  });

  it("answers a body that isn't JSON with invalidRequest", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
    );
    const res = await app.request(
      "http://worker.test/oauth/exchange",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: "{not json",
      }),
      env,
    );
    expect(res.status).toBe(400);
    expect(await res.json()).toEqual({
      code: "invalidRequest",
      message: "body",
    });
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
    expect(await res.json()).toEqual({
      code: "invalidRequest",
      message: "body",
    });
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
    expect(await res.json()).toEqual({
      code: "invalidRequest",
      message: "body",
    });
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
    expect(await res.json()).toEqual({ code: "githubUnreachable" });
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
    expect(await res.json()).toEqual({
      code: "invalidRequest",
      message: "body",
    });
  });
});

describe("404", () => {
  it("returns the contract's notFound for unknown routes", async () => {
    const res = await app.request("http://worker.test/nope", undefined, env);
    expect(res.status).toBe(404);
    expect(await res.json()).toEqual({ code: "notFound", message: "route" });
  });
});
