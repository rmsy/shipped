import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../src/index";
import { _resetJwksCacheForTests } from "../src/app-check";
import {
  LINK_KEYS_HEADER,
  logResponseSchema,
  type LogResponse,
} from "../src/contract";
import type { Env } from "../src/env";
import { unixNow } from "../src/errors";
import { newLinkKey } from "../src/link-keys";
import {
  LOG_OVERLAP_SECONDS,
  mergeRows,
  notePullRequest,
  PENDING_SQUASH,
  readLog,
  writeCounted,
  type LogWrite,
} from "../src/log";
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

let logLimit: FakeLimiter;
let workerEnv: Env;
let handle: FetchMockHandle | null = null;

beforeEach(async () => {
  await resetDb();
  _resetJwksCacheForTests();
  ({ env: workerEnv, log: logLimit } = envWithFakeLimiters());
  handle = mockFetch(
    appCheckJwksHandler(() => new Response("unexpected", { status: 500 })),
  );
});

afterEach(() => {
  handle?.restore();
  handle = null;
});

// --- Seeding ------------------------------------------------------------------

const DAY = 24 * 60 * 60;
const ALICE = 5550001;
const BOB = 5550002;
const CAROL = 5550003;

const now = unixNow;

interface Row {
  account: number;
  id: string;
  repo?: string;
  branch?: string;
  defaultBranch?: string;
  receivedAt: number;
  landedAt?: number;
  weight?: number;
  squash?: boolean;
  coAuthor?: boolean;
  writtenAt?: number;
}

function insertRow(r: Row): D1PreparedStatement {
  return env.DB.prepare(
    `INSERT INTO commit_log
       (account_id, commit_id, repo, branch, default_branch, received_at,
        landed_at, weight, squash, co_author, written_at)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)`,
  ).bind(
    r.account,
    r.id,
    r.repo ?? "rmsy/shipped",
    r.branch ?? "main",
    r.defaultBranch ?? "main",
    r.receivedAt,
    r.landedAt ?? null,
    r.weight ?? 1,
    r.squash ? 1 : 0,
    r.coAuthor ? 1 : 0,
    r.writtenAt ?? r.landedAt ?? r.receivedAt,
  );
}

async function seedLog(...rows: Row[]): Promise<void> {
  await env.DB.batch(rows.map(insertRow));
}

// --- Requests -----------------------------------------------------------------

async function getLog(
  keys: string | undefined,
  query = "",
  appCheck = true,
): Promise<Response> {
  const headers: Record<string, string> = {};
  if (keys !== undefined) headers[LINK_KEYS_HEADER] = keys;
  const init: RequestInit = { method: "GET", headers };
  return app.request(
    `http://worker.test/log${query}`,
    appCheck ? await withValidAppCheck(init) : init,
    workerEnv,
  );
}

async function logOf(keys: string, query = ""): Promise<LogResponse> {
  const res = await getLog(keys, query);
  expect(res.status).toBe(200);
  expect(res.headers.get("cache-control")).toBe("no-store");
  return logResponseSchema.parse(await res.json());
}

// --- GET /log -----------------------------------------------------------------

describe("GET /log", () => {
  it("answers only the caller's accounts' commits", async () => {
    const alice = await seedAccount(ALICE);
    await seedAccount(BOB);
    const t = now() - 3600;
    await seedLog(
      { account: ALICE, id: "aaaaaaaaaaaa", receivedAt: t, landedAt: t },
      { account: BOB, id: "bbbbbbbbbbbb", receivedAt: t, landedAt: t },
    );
    const body = await logOf(alice);
    expect(body.commits.map((c) => c.id)).toEqual(["aaaaaaaaaaaa"]);
    expect(body.accounts).toEqual([
      { id: ALICE, login: "user5550001", state: "active" },
    ]);
    expect(body.v).toBe(1);
    expect(
      Math.abs(body.asOf - (now() - LOG_OVERLAP_SECONDS)),
    ).toBeLessThanOrEqual(1);
  });

  it("answers only the last 7 days, counting a late landing", async () => {
    const alice = await seedAccount(ALICE);
    const n = now();
    await seedLog(
      { account: ALICE, id: "000000000001", receivedAt: n - 7 * DAY - 60 },
      { account: ALICE, id: "000000000002", receivedAt: n - 7 * DAY + 60 },
      {
        account: ALICE,
        id: "000000000003",
        branch: "feature",
        receivedAt: n - 9 * DAY,
        landedAt: n - DAY,
      },
    );
    const body = await logOf(alice);
    expect(body.commits.map((c) => c.id)).toEqual([
      "000000000003",
      "000000000002",
    ]);
    expect(body.commits[0]).toMatchObject({
      branch: "feature",
      receivedAt: n - 9 * DAY,
      landedAt: n - DAY,
    });
  });

  it("answers only rows written at or after since", async () => {
    const alice = await seedAccount(ALICE);
    const n = now();
    await seedLog(
      {
        account: ALICE,
        id: "000000000001",
        receivedAt: n - 300,
        writtenAt: n - 300,
      },
      {
        account: ALICE,
        id: "000000000002",
        receivedAt: n - 200,
        writtenAt: n - 200,
      },
      // Landed later: its row was rewritten after `since`.
      {
        account: ALICE,
        id: "000000000003",
        receivedAt: n - 3 * DAY,
        landedAt: n - 100,
        writtenAt: n - 100,
      },
    );
    const body = await logOf(alice, `?since=${n - 200}`);
    expect(body.commits.map((c) => c.id)).toEqual([
      "000000000003",
      "000000000002",
    ]);

    const next = await logOf(alice, `?since=${n + 1}`);
    expect(next.commits).toEqual([]);
  });

  it("answers an asOf that overlaps rows committed late", async () => {
    const alice = await seedAccount(ALICE);
    const first = await logOf(alice);
    expect(first.commits).toEqual([]);
    // Stamped by its writer just before that answer, but committed after it.
    const n = now();
    await seedLog({
      account: ALICE,
      id: "000000000009",
      receivedAt: n - 10,
      writtenAt: n - 2,
    });
    const next = await logOf(alice, `?since=${first.asOf}`);
    expect(next.commits.map((c) => c.id)).toEqual(["000000000009"]);
  });

  it("merges one commit for two of the caller's accounts", async () => {
    const alice = await seedAccount(ALICE);
    const bob = await seedAccount(BOB);
    const t = now() - 3600;
    await seedLog(
      { account: ALICE, id: "abcdefabcdef", receivedAt: t, weight: 1 },
      {
        account: BOB,
        id: "abcdefabcdef",
        receivedAt: t,
        landedAt: t + 60,
        weight: 3,
        squash: true,
        coAuthor: true,
      },
    );
    const body = await logOf(`${alice},${bob}`);
    expect(body.commits).toEqual([
      {
        id: "abcdefabcdef",
        repo: "rmsy/shipped",
        branch: "main",
        defaultBranch: "main",
        receivedAt: t,
        landedAt: t + 60,
        weight: 3,
        squash: true,
        accounts: [ALICE, BOB],
        coAuthors: [BOB],
      },
    ]);
    expect(body.accounts.map((a) => a.id)).toEqual([ALICE, BOB]);
  });

  it("leaves out a refused key's account and keeps the rest", async () => {
    const alice = await seedAccount(ALICE);
    const carol = await seedAccount(CAROL, "needsReconnect", [41]);
    const body = await logOf(`${newLinkKey()},${alice},${carol},${alice}`);
    expect(body.accounts).toEqual([
      { id: ALICE, login: "user5550001", state: "active" },
      { id: CAROL, login: "user5550003", state: "needsReconnect" },
    ]);
  });

  it("answers an account with no installation left as appNotInstalled", async () => {
    const carol = await seedAccount(CAROL, "needsReconnect");
    const body = await logOf(carol);
    expect(body.accounts).toEqual([
      { id: CAROL, login: "user5550003", state: "appNotInstalled" },
    ]);
  });

  it("refuses a request whose keys are all bad", async () => {
    await seedAccount(ALICE);
    await expectError(
      await getLog(`${newLinkKey()},${newLinkKey()}`),
      401,
      "badLinkKey",
    );
  });

  it.each([
    ["no key header", undefined, ""],
    ["a malformed key", "short", ""],
    ["a negative since", "KEY", "?since=-1"],
    ["a fractional since", "KEY", "?since=1.5"],
    ["a word for since", "KEY", "?since=yesterday"],
  ])("refuses %s", async (_, keys, query) => {
    const key = await seedAccount(ALICE);
    await expectError(
      await getLog(keys === "KEY" ? key : keys, query),
      400,
      "invalidRequest",
    );
  });

  it("is limited per set of keys, in any order", async () => {
    const alice = await seedAccount(ALICE);
    const bob = await seedAccount(BOB);
    await logOf(`${alice},${bob}`);
    await logOf(`${bob},${alice}`);
    expect(logLimit.keys).toHaveLength(2);
    expect(logLimit.keys[0]).toBe(logLimit.keys[1]);
    expect(logLimit.keys[0]).toMatch(/^log:[0-9a-f]{64}$/);

    logLimit.allow = false;
    const body = await expectError(await getLog(alice), 429, "rateLimited");
    expect(body.retryAfter).toBe(60);
  });

  it("measures the answer at 7 days of heavy use (500 commits)", async () => {
    const alice = await seedAccount(ALICE);
    const bob = await seedAccount(BOB);
    const n = now();
    const rows: Row[] = Array.from({ length: 500 }, (_, i) => ({
      account: i % 5 === 0 ? BOB : ALICE,
      id: i.toString(16).padStart(12, "0"),
      repo: `some-organization/a-fairly-long-repository-name-${i % 7}`,
      branch: i % 3 === 0 ? `feature/ticket-${i}-a-descriptive-branch` : "main",
      defaultBranch: "main",
      receivedAt: n - 7 * DAY + 600 + i * 1200,
      landedAt: n - 7 * DAY + 600 + i * 1200 + 60,
      weight: i % 50 === 0 ? 12 : 1,
      squash: i % 50 === 0,
      coAuthor: i % 10 === 0,
    }));
    // D1 takes at most 100 statements' worth comfortably per batch.
    for (let i = 0; i < rows.length; i += 100) {
      await seedLog(...rows.slice(i, i + 100));
    }

    const res = await getLog(`${alice},${bob}`);
    const text = await res.text();
    const body = logResponseSchema.parse(JSON.parse(text));
    expect(body.commits).toHaveLength(500);

    const bytes = new TextEncoder().encode(text).byteLength;
    const gzipped = await new Response(
      new Blob([text]).stream().pipeThrough(new CompressionStream("gzip")),
    ).arrayBuffer();
    console.log(
      `log answer, 500 commits: ${bytes} bytes, ${gzipped.byteLength} gzipped`,
    );
    // The PR records the measured size; this keeps it from growing unnoticed.
    expect(bytes).toBeLessThan(150_000);
  });
});

// --- readLog and mergeRows -------------------------------------------------------

describe("readLog", () => {
  it("answers nothing for no accounts", async () => {
    expect(await readLog(env.DB, { accountIds: [], now: now() })).toEqual([]);
  });
});

describe("mergeRows", () => {
  const base = {
    commit_id: "abcdefabcdef",
    repo: "rmsy/shipped",
    branch: "main",
    default_branch: "main",
    received_at: 100,
    landed_at: null,
    weight: 1,
    squash: 0,
    co_author: 0,
  };

  it("keeps the earliest times, the highest weight and every account", () => {
    const merged = mergeRows([
      { ...base, account_id: 1, branch: "feature", landed_at: 300 },
      {
        ...base,
        account_id: 2,
        received_at: 150,
        landed_at: 200,
        weight: 4,
        co_author: 1,
      },
      { ...base, account_id: 3, received_at: 160 },
    ]);
    expect(merged).toEqual([
      {
        id: "abcdefabcdef",
        repo: "rmsy/shipped",
        branch: "feature",
        defaultBranch: "main",
        receivedAt: 100,
        landedAt: 200,
        weight: 4,
        squash: false,
        accounts: [1, 2, 3],
        coAuthors: [2],
      },
    ]);
  });

  it("leaves landedAt out until a row has one", () => {
    const [only] = mergeRows([{ ...base, account_id: 1 }]);
    expect(only).not.toHaveProperty("landedAt");
  });
});

describe("writeCounted", () => {
  const write = (over: Partial<LogWrite> & { account: number }): LogWrite => ({
    id: "abcdefabcdef",
    repo: "rmsy/shipped",
    branch: "main",
    defaultBranch: "main",
    receivedAt: 100,
    weight: 1,
    squash: false,
    coAuthor: false,
    ...over,
  });

  it("answers every account's rows of the commit, unmerged, each with its own repo and branch", async () => {
    await seedAccount(ALICE);
    await seedAccount(BOB);
    // Alice's earlier row of the ID, from her private repo.
    await seedLog({
      account: ALICE,
      id: "abcdefabcdef",
      repo: "alice/private-plans",
      branch: "secret-launch",
      receivedAt: 100,
    });

    // Bob's push of the same ID, in his own repo.
    const rows = await writeCounted(env.DB, [
      write({
        account: BOB,
        repo: "bob/lookalike",
        branch: "trap",
        receivedAt: 200,
        landedAt: 200,
      }),
    ]);

    expect(
      rows.map((r) => [
        r.account_id,
        r.repo,
        r.branch,
        r.received_at,
        r.changed,
      ]),
    ).toEqual([
      [ALICE, "alice/private-plans", "secret-launch", 100, false],
      [BOB, "bob/lookalike", "trap", 200, true],
    ]);
    // Read as Bob's device reads the log, his row alone.
    expect(await readLog(env.DB, { accountIds: [BOB], now: 300 })).toEqual(
      mergeRows(rows.filter((r) => r.account_id === BOB)),
    );
  });

  it("answers nothing for nothing to write", async () => {
    expect(await writeCounted(env.DB, [])).toEqual([]);
  });

  it("marks a row changed only when the write changed it", async () => {
    await seedAccount(ALICE);
    await seedLog({ account: ALICE, id: "abcdefabcdef", receivedAt: 100 });
    const changed = async (over: Partial<LogWrite>) =>
      (await writeCounted(env.DB, [write({ account: ALICE, ...over })])).map(
        (r) => r.changed,
      );

    // Later, with nothing new: the row stays as it was.
    expect(await changed({ receivedAt: 200 })).toEqual([false]);
    // It lands.
    expect(await changed({ receivedAt: 200, landedAt: 200 })).toEqual([true]);
    expect(await changed({ receivedAt: 300, landedAt: 300 })).toEqual([false]);
    expect(await changed({ receivedAt: 300, coAuthor: true })).toEqual([true]);
  });

  it("marks the squash it completed and the rows it raised, not another repo's", async () => {
    await seedAccount(ALICE);
    await seedAccount(BOB);
    await seedAccount(CAROL);
    await seedLog(
      // Carol's pull request, noted before its push.
      {
        account: CAROL,
        id: "abcdefabcdef",
        repo: "carol/app",
        receivedAt: PENDING_SQUASH,
        weight: 4,
        squash: true,
      },
      // Alice's own commit with the same ID, elsewhere.
      {
        account: ALICE,
        id: "abcdefabcdef",
        repo: "alice/lookalike",
        receivedAt: 100,
      },
    );

    // Bob pushes the squash alone.
    const rows = await writeCounted(
      env.DB,
      [
        write({
          account: BOB,
          repo: "carol/app",
          receivedAt: 200,
          landedAt: 200,
        }),
      ],
      {
        id: "abcdefabcdef",
        repo: "carol/app",
        branch: "main",
        receivedAt: 200,
      },
    );

    expect(
      rows.map((r) => [r.account_id, r.repo, r.weight, r.changed]),
    ).toEqual([
      [ALICE, "alice/lookalike", 1, false],
      [BOB, "carol/app", 4, true],
      [CAROL, "carol/app", 4, true],
    ]);
  });

  describe("only if a pull request noted the commit", () => {
    const id = "abcdefabcdef";
    const landing = (repo: string) =>
      writeCounted(
        env.DB,
        [
          write({
            account: BOB,
            repo,
            receivedAt: 200,
            landedAt: 200,
            coAuthor: true,
          }),
        ],
        { id, repo, branch: "main", receivedAt: 200, onlyIfPending: true },
      );
    const pending = {
      account: ALICE,
      id,
      repo: "alice/app",
      receivedAt: PENDING_SQUASH,
      weight: 4,
      squash: true,
    };

    beforeEach(async () => {
      await seedAccount(ALICE);
      await seedAccount(BOB);
    });

    it("writes the landing when one did, and nothing the second time", async () => {
      await seedLog(pending);
      expect(
        (await landing("Alice/App")).map((r) => [
          r.account_id,
          r.weight,
          r.landed_at,
          r.changed,
        ]),
      ).toEqual([
        [ALICE, 4, 200, true],
        [BOB, 4, 200, true],
      ]);
      expect(await landing("Alice/App")).toEqual([]);
    });

    it("writes nothing when none did, or only one in another repo", async () => {
      expect(await landing("alice/app")).toEqual([]);
      await seedLog(pending);
      expect(await landing("bob/lookalike")).toEqual([]);
      const { results } = await env.DB.prepare(
        "SELECT account_id, received_at FROM commit_log",
      ).all();
      expect(results).toEqual([
        { account_id: ALICE, received_at: PENDING_SQUASH },
      ]);
    });
  });
});

describe("notePullRequest", () => {
  it("marks the rows it raised, and none when noted again", async () => {
    await seedAccount(ALICE);
    await seedAccount(BOB);
    // Bob pushed Alice's squash alone.
    await seedLog({
      account: BOB,
      id: "abcdefabcdef",
      repo: "alice/app",
      receivedAt: 100,
      landedAt: 100,
    });
    const note = async () =>
      (
        await notePullRequest(env.DB, {
          id: "abcdefabcdef",
          repo: "alice/app",
          defaultBranch: "main",
          author: ALICE,
          commits: 4,
        })
      ).map((r) => [r.account_id, r.weight, r.changed]);

    expect(await note()).toEqual([
      [ALICE, 4, true],
      [BOB, 4, true],
    ]);
    // GitHub delivers it again.
    expect(await note()).toEqual([
      [ALICE, 4, false],
      [BOB, 4, false],
    ]);
  });

  it("leaves the author's row in another repo alone when it is written while the pull request is noted", async () => {
    await seedAccount(ALICE);
    await seedAccount(BOB);
    // Bob pushed the pull request's squash alone; Alice, its author, has no
    // row of it yet.
    await seedLog({
      account: BOB,
      id: "abcdefabcdef",
      repo: "alice/app",
      receivedAt: 100,
      landedAt: 100,
    });

    // Alice's own commit with the same ID, in another repo, lands between
    // the pull request's read and its write.
    let batches = 0;
    const racing = {
      prepare: (query: string) => env.DB.prepare(query),
      batch: async (statements: D1PreparedStatement[]) => {
        if (++batches === 2) {
          await insertRow({
            account: ALICE,
            id: "abcdefabcdef",
            repo: "alice/lookalike",
            receivedAt: 150,
          }).run();
        }
        return env.DB.batch(statements);
      },
    } as unknown as D1Database;

    const sent = await notePullRequest(racing, {
      id: "abcdefabcdef",
      repo: "Alice/App",
      defaultBranch: "main",
      author: ALICE,
      commits: 4,
    });

    expect(batches).toBe(2);
    expect(sent.map((r) => [r.account_id, r.repo, r.weight, r.squash])).toEqual(
      [[BOB, "alice/app", 4, 1]],
    );
    const { results } = await env.DB.prepare(
      `SELECT repo, received_at, landed_at, weight, squash FROM commit_log
        WHERE account_id = ?1`,
    )
      .bind(ALICE)
      .all();
    expect(results).toEqual([
      {
        repo: "alice/lookalike",
        received_at: 150,
        landed_at: null,
        weight: 1,
        squash: 0,
      },
    ]);
  });
});
