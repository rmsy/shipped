import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../src/index";
import { ACCOUNT_TABLES } from "../src/accounts";
import { _resetJwksCacheForTests } from "../src/app-check";
import {
  LINK_KEYS_HEADER,
  connectResponseSchema,
  refreshResponseSchema,
} from "../src/contract";
import { emailHash, emailHashes } from "../src/email-hash";
import type { Env } from "../src/env";
import { hashLinkKey, newLinkKey } from "../src/link-keys";
import {
  appCheckJwksHandler,
  envWithFakeLimiters,
  expectError,
  mockFetch,
  resetDb,
  withValidAppCheck,
  type FakeLimiter,
  type FetchCall,
  type FetchMockHandle,
} from "./helpers";

const EMAIL_KEY = "test-email-hash-key-0123456789abcdef";
const TOKEN = "ghu_connectTokenForTests";
let workerEnv: Env = env;
let connectLimit: FakeLimiter;
let handle: FetchMockHandle | null = null;

beforeEach(async () => {
  const limited = envWithFakeLimiters();
  workerEnv = { ...limited.env, EMAIL_HASH_KEY: EMAIL_KEY };
  connectLimit = limited.connect;
  await resetDb();
  _resetJwksCacheForTests();
});

afterEach(() => {
  handle?.restore();
  handle = null;
});

// --- A fake GitHub ----------------------------------------------------------

interface FakeGitHub {
  user?: { id: number; login: string };
  installations?: number[];
  emails?: { email: string; verified: boolean }[];
  /** A status to answer one path's calls with. */
  checkStatus?: number;
  installationsStatus?: number;
  emailsStatus?: number;
  /**
   * Runs before the token check is answered, to stand for something
   * happening meanwhile. If it throws, GitHub can't be reached.
   */
  beforeCheck?: () => Promise<void>;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

/** Where GitHub says whether Shipped's App issued a token. */
const CHECK_PATH = `/applications/${env.GITHUB_CLIENT_ID}/token`;

function fakeGitHub(fake: FakeGitHub): FetchMockHandle {
  handle?.restore();
  handle = mockFetch(
    appCheckJwksHandler(async (req) => {
      const url = new URL(req.url);
      if (url.hostname !== "api.github.com") {
        return new Response("unexpected", { status: 500 });
      }
      switch (url.pathname) {
        case CHECK_PATH:
          await fake.beforeCheck?.();
          if (fake.checkStatus !== undefined) {
            return json({ message: "nope" }, fake.checkStatus);
          }
          return json({
            id: 1,
            app: { client_id: env.GITHUB_CLIENT_ID },
            user: fake.user ?? { id: 5550001, login: "octo-shipper" },
          });
        case "/user/installations": {
          if (fake.installationsStatus !== undefined) {
            return json({ message: "nope" }, fake.installationsStatus);
          }
          const ids = fake.installations ?? [70000002, 70000011];
          return json({
            total_count: ids.length,
            installations: ids.map((id) => ({ id })),
          });
        }
        case "/user/emails":
          if (fake.emailsStatus !== undefined) {
            return json({ message: "nope" }, fake.emailsStatus);
          }
          return json(
            fake.emails ?? [
              { email: "Octo@Example.com", verified: true, primary: true },
              { email: "octo@work.example", verified: true, primary: false },
              { email: "unverified@example.com", verified: false },
            ],
          );
        default:
          return new Response("unexpected", { status: 500 });
      }
    }),
  );
  return handle;
}

function githubRequests(): FetchCall[] {
  return (handle?.calls ?? []).filter(
    (c) => new URL(c.url).hostname === "api.github.com",
  );
}

/** The paths GitHub was asked, in order. */
function githubPaths(): string[] {
  return githubRequests().map((c) => new URL(c.url).pathname);
}

function githubCalls(): number {
  return githubRequests().length;
}

/**
 * GitHub's answers about the token of someone who signed in to another
 * GitHub App: the check has never heard of it, while the calls made with the
 * token itself work and list that App's installations.
 */
const FROM_ANOTHER_APP: FakeGitHub = {
  checkStatus: 404,
  installations: [99999999],
};

const UNREACHABLE: FakeGitHub = {
  beforeCheck: () => Promise.reject(new TypeError("network")),
};

// --- Requests ---------------------------------------------------------------

async function call(
  method: string,
  path: string,
  opts: {
    body?: unknown;
    keys?: string;
    appCheck?: boolean;
    rawBody?: string;
    /** The caller's address, as Cloudflare would give it. */
    ip?: string;
  } = {},
): Promise<Response> {
  const headers: Record<string, string> = {};
  if (opts.body !== undefined || opts.rawBody !== undefined) {
    headers["content-type"] = "application/json";
  }
  if (opts.keys !== undefined) headers[LINK_KEYS_HEADER] = opts.keys;
  if (opts.ip !== undefined) headers["cf-connecting-ip"] = opts.ip;
  const body =
    opts.rawBody ??
    (opts.body === undefined ? null : JSON.stringify(opts.body));
  const init: RequestInit = { method, headers, body };
  return app.request(
    `http://worker.test${path}`,
    opts.appCheck === false ? init : await withValidAppCheck(init),
    workerEnv,
  );
}

function connect(token = TOKEN, keys?: string): Promise<Response> {
  const body = { githubToken: token };
  return call(
    "POST",
    "/accounts/connect",
    keys === undefined ? { body } : { body, keys },
  );
}

function refresh(id: number, key: string, token = TOKEN): Promise<Response> {
  return call("POST", `/accounts/${id}/refresh`, {
    body: { githubToken: token },
    keys: key,
  });
}

function remove(
  id: number,
  key: string,
  removedAt?: number | string,
): Promise<Response> {
  const query = removedAt === undefined ? "" : `?removedAt=${removedAt}`;
  return call("DELETE", `/accounts/${id}${query}`, { keys: key });
}

/** A successful connect's answer, with or without a key. */
async function connectAnswer(fake: FakeGitHub = {}, keys?: string) {
  fakeGitHub(fake);
  const res = await connect(TOKEN, keys);
  expect(res.status).toBe(200);
  expect(res.headers.get("cache-control")).toBe("no-store");
  return connectResponseSchema.parse(await res.json());
}

/** A successful connect that made a new key. */
async function connected(fake: FakeGitHub = {}, keys?: string) {
  const body = await connectAnswer(fake, keys);
  expect(body.linkKey).toBeDefined();
  return { ...body, linkKey: body.linkKey ?? "" };
}

// --- Reading the database -----------------------------------------------------

async function rows<T>(sql: string, ...binds: unknown[]): Promise<T[]> {
  return (
    await env.DB.prepare(sql)
      .bind(...binds)
      .all<T>()
  ).results;
}

async function count(table: string, accountId: number): Promise<number> {
  const [row] = await rows<{ n: number }>(
    `SELECT count(*) AS n FROM ${table} WHERE account_id = ?1`,
    accountId,
  );
  return row?.n ?? 0;
}

async function installationsOf(id: number): Promise<number[]> {
  return (
    await rows<{ installation_id: number }>(
      "SELECT installation_id FROM account_installations WHERE account_id = ?1 ORDER BY installation_id",
      id,
    )
  ).map((r) => r.installation_id);
}

async function emailHashesOf(id: number): Promise<string[]> {
  return (
    await rows<{ email_hash: string }>(
      "SELECT email_hash FROM account_emails WHERE account_id = ?1 ORDER BY email_hash",
      id,
    )
  ).map((r) => r.email_hash);
}

/** Every text value in every table, to show what was never stored. */
async function everythingStored(): Promise<string> {
  const tables = await rows<{ name: string }>(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '_cf_%' AND name <> 'd1_migrations'",
  );
  const all = await Promise.all(
    tables.map((t) => rows<Record<string, unknown>>(`SELECT * FROM ${t.name}`)),
  );
  return JSON.stringify(all);
}

// --- Connect ------------------------------------------------------------------

describe("POST /accounts/connect", () => {
  it("stores the account, its installations and keyed email hashes, and returns a link key", async () => {
    const body = await connected();
    expect(body.account).toEqual({
      id: 5550001,
      login: "octo-shipper",
      state: "active",
    });

    const [account] = await rows<{ login: string; state: string }>(
      "SELECT login, state FROM accounts WHERE id = 5550001",
    );
    expect(account).toEqual({ login: "octo-shipper", state: "active" });
    expect(await installationsOf(5550001)).toEqual([70000002, 70000011]);

    // Only verified addresses, normalized, keyed.
    const expected = await emailHashes(EMAIL_KEY, [
      "octo@example.com",
      "octo@work.example",
    ]);
    expect(await emailHashesOf(5550001)).toEqual([...expected].sort());

    const [key] = await rows<{ key_hash: string }>(
      "SELECT key_hash FROM link_keys WHERE account_id = 5550001",
    );
    expect(key?.key_hash).toBe(await hashLinkKey(body.linkKey));
  });

  it("stores neither the token, the key nor any email address", async () => {
    const { linkKey } = await connected();
    const stored = (await everythingStored()).toLowerCase();
    expect(stored).not.toContain(TOKEN.toLowerCase());
    expect(stored).not.toContain(linkKey.toLowerCase());
    expect(stored).not.toContain("octo@example.com");
    expect(stored).not.toContain("octo@work.example");
    expect(stored).not.toContain("unverified");
  });

  it("checks the token as Shipped's App first, then asks with the token", async () => {
    await connected();
    const [check, ...others] = githubRequests();
    expect(githubPaths()[0]).toBe(CHECK_PATH);
    expect(check?.method).toBe("POST");
    expect(check?.headers.authorization).toBe(
      `Basic ${btoa(`${env.GITHUB_CLIENT_ID}:${env.GITHUB_CLIENT_SECRET}`)}`,
    );
    expect(JSON.parse(check?.body ?? "")).toEqual({ access_token: TOKEN });

    expect(githubPaths().slice(1).sort()).toEqual([
      "/user/emails",
      "/user/installations",
    ]);
    for (const c of others) {
      expect(c.headers.authorization).toBe(`Bearer ${TOKEN}`);
    }
  });

  // 404 for a token another App issued, or an expired or revoked one; 422
  // for something GitHub doesn't read as a token.
  it.each([404, 422])(
    "refuses a token Shipped's App didn't issue (%i), and stores nothing",
    async (checkStatus) => {
      fakeGitHub({ ...FROM_ANOTHER_APP, checkStatus });
      await expectError(await connect(), 401, "githubTokenInvalid");
      expect(githubPaths()).toEqual([CHECK_PATH]);
      expect(await everythingStored()).toBe("[[],[],[],[],[],[],[]]");
    },
  );

  it("changes nothing of a linked account for another App's token", async () => {
    await connected();
    const before = await everythingStored();
    fakeGitHub(FROM_ANOTHER_APP);
    await expectError(await connect(), 401, "githubTokenInvalid");
    expect(await everythingStored()).toBe(before);
  });

  it("answers githubUnreachable when the check can't be reached", async () => {
    fakeGitHub(UNREACHABLE);
    await expectError(await connect(), 502, "githubUnreachable");
    expect(githubPaths()).toEqual([CHECK_PATH]);
    expect(await everythingStored()).toBe("[[],[],[],[],[],[],[]]");
  });

  // 401: the Worker's own credentials; 403 and 429: rate limits. None says
  // anything about the token, so the user isn't told to sign in again.
  it.each([401, 403, 429, 500])(
    "doesn't blame the token when the check answers %i",
    async (checkStatus) => {
      fakeGitHub({ checkStatus });
      await expectError(await connect(), 502, "githubUnreachable");
      expect(githubPaths()).toEqual([CHECK_PATH]);
    },
  );

  it("refuses a token GitHub rejects after the check, and stores nothing", async () => {
    fakeGitHub({ installationsStatus: 401 });
    await expectError(await connect(), 401, "githubTokenInvalid");
    expect(await everythingStored()).toBe("[[],[],[],[],[],[],[]]");
  });

  it("answers githubUnreachable when GitHub errors after the check", async () => {
    fakeGitHub({ installationsStatus: 503 });
    await expectError(await connect(), 502, "githubUnreachable");
  });

  it("refuses a token whose user reaches no installation, and stores nothing", async () => {
    fakeGitHub({ installations: [] });
    await expectError(await connect(), 422, "appNotInstalled");
    expect(await count("link_keys", 5550001)).toBe(0);
    expect(await rows("SELECT * FROM accounts")).toHaveLength(0);
  });

  it("adds a key on a second connect and keeps the first one working", async () => {
    const first = await connected();
    const second = await connected();
    expect(second.linkKey).not.toBe(first.linkKey);
    expect(await count("link_keys", 5550001)).toBe(2);

    fakeGitHub({});
    expect((await refresh(5550001, first.linkKey)).status).toBe(200);
    expect((await refresh(5550001, second.linkKey)).status).toBe(200);
  });

  describe("rate limit (#460)", () => {
    /** The key a connect from `ip` is counted under. */
    async function limitKey(ip?: string): Promise<string | undefined> {
      fakeGitHub({});
      const body = { githubToken: TOKEN };
      const res = await call(
        "POST",
        "/accounts/connect",
        ip === undefined ? { body } : { body, ip },
      );
      expect(res.status).toBe(200);
      return connectLimit.keys.at(-1);
    }

    it("answers rateLimited over the limit, without asking GitHub", async () => {
      fakeGitHub({});
      connectLimit.allow = false;
      const res = await connect();
      const body = await expectError(res, 429, "rateLimited");
      expect(body.retryAfter).toBe(60);
      expect(res.headers.get("retry-after")).toBe("60");
      expect(githubCalls()).toBe(0);
      expect(await rows("SELECT * FROM accounts")).toHaveLength(0);
    });

    it("counts by IPv4 address, whatever the token", async () => {
      expect(await limitKey("203.0.113.7")).toBe("connect:203.0.113.7");
      expect(await limitKey("203.0.113.8")).toBe("connect:203.0.113.8");
      // An IPv4 address written as IPv6 is still one address.
      expect(await limitKey("::ffff:203.0.113.7")).toBe(
        "connect:::ffff:203.0.113.7",
      );
    });

    it.each([
      ["2001:db8:1:1234:3:4:5:6", "2001:0db8:0001:1200::/56"],
      ["2001:db8:1:12ff::9", "2001:0db8:0001:1200::/56"],
      ["2001:db8:1:1300::9", "2001:0db8:0001:1300::/56"],
      ["2001:db8::1", "2001:0db8:0000:0000::/56"],
      ["2001::1234:5:6:7:8", "2001:0000:0000:1200::/56"],
    ])("counts IPv6 address %s by its network", async (ip, network) => {
      expect(await limitKey(ip)).toBe(`connect:${network}`);
    });

    it("counts callers without an address together", async () => {
      expect(await limitKey()).toBe("connect:unknown");
    });

    it("doesn't count refreshes, which need a link key first", async () => {
      const { linkKey } = await connected();
      connectLimit.allow = false;
      expect((await refresh(5550001, linkKey)).status).toBe(200);
      expect(connectLimit.keys).toHaveLength(1);
    });
  });

  describe("with the keys the device holds (#317)", () => {
    const OTHER = { user: { id: 5550002, login: "other-shipper" } };

    it("adds no key when one of them is the account's, and answers without one", async () => {
      const { linkKey } = await connected();
      const again = await connectAnswer({}, linkKey);
      expect(again).toEqual({
        account: { id: 5550001, login: "octo-shipper", state: "active" },
      });
      expect(await count("link_keys", 5550001)).toBe(1);

      fakeGitHub({});
      expect((await refresh(5550001, linkKey)).status).toBe(200);
    });

    it("finds the account's key among other accounts' keys and unknown ones", async () => {
      const theirs = await connected(OTHER);
      const mine = await connected();
      const again = await connectAnswer(
        {},
        [theirs.linkKey, newLinkKey(), mine.linkKey].join(","),
      );
      expect(again.linkKey).toBeUndefined();
      expect(again.account.id).toBe(5550001);
      expect(await count("link_keys", 5550001)).toBe(1);
      expect(await count("link_keys", 5550002)).toBe(1);
    });

    it("revokes no key: every key the account had keeps working", async () => {
      const first = await connected();
      const second = await connected();
      await connectAnswer({}, first.linkKey);
      expect(await count("link_keys", 5550001)).toBe(2);

      fakeGitHub({});
      expect((await refresh(5550001, first.linkKey)).status).toBe(200);
      expect((await refresh(5550001, second.linkKey)).status).toBe(200);
    });

    it("makes a new key when they are only other accounts' keys", async () => {
      const theirs = await connected(OTHER);
      const mine = await connected({}, theirs.linkKey);
      expect(mine.account.id).toBe(5550001);
      expect(await count("link_keys", 5550001)).toBe(1);
      expect(await count("link_keys", 5550002)).toBe(1);
      // The token decided the account: the other account's key didn't
      // reach it.
      expect((await rows("SELECT * FROM accounts")).length).toBe(2);
      fakeGitHub({});
      expect((await refresh(5550001, mine.linkKey)).status).toBe(200);
    });

    it("makes a new key when the Worker knows none of them", async () => {
      await connected({}, newLinkKey());
      expect(await count("link_keys", 5550001)).toBe(1);
    });

    it("makes a new key when the account was removed since", async () => {
      const { linkKey } = await connected();
      fakeGitHub({});
      expect((await remove(5550001, linkKey)).status).toBe(204);
      const again = await connected({}, linkKey);
      expect(again.linkKey).not.toBe(linkKey);
      expect(await count("link_keys", 5550001)).toBe(1);
    });

    it("clears a needs-reconnecting mark and keeps the key", async () => {
      const { linkKey } = await connected();
      await env.DB.prepare(
        "UPDATE accounts SET state = 'needsReconnect' WHERE id = 5550001",
      ).run();
      const again = await connectAnswer({}, linkKey);
      expect(again).toEqual({
        account: { id: 5550001, login: "octo-shipper", state: "active" },
      });
      expect(await count("link_keys", 5550001)).toBe(1);
    });

    it("refuses a malformed header before asking GitHub", async () => {
      fakeGitHub({});
      await expectError(
        await connect(TOKEN, "not-a-link-key"),
        400,
        "invalidRequest",
      );
      expect(githubCalls()).toBe(0);
      expect(await rows("SELECT * FROM accounts")).toHaveLength(0);
    });
  });

  it("clears a needs-reconnecting mark", async () => {
    await connected();
    await env.DB.prepare(
      "UPDATE accounts SET state = 'needsReconnect' WHERE id = 5550001",
    ).run();
    const again = await connected();
    expect(again.account.state).toBe("active");
    const [account] = await rows<{ state: string }>(
      "SELECT state FROM accounts WHERE id = 5550001",
    );
    expect(account?.state).toBe("active");
  });

  it("marks a linked account that now reaches no installation", async () => {
    await connected();
    fakeGitHub({ installations: [] });
    await expectError(await connect(), 422, "appNotInstalled");
    expect(await installationsOf(5550001)).toEqual([]);
    const [account] = await rows<{ state: string }>(
      "SELECT state FROM accounts WHERE id = 5550001",
    );
    expect(account?.state).toBe("needsReconnect");
    expect(await count("link_keys", 5550001)).toBe(1);
  });

  it("connects without emails when GitHub fails to list them", async () => {
    await connected({ emailsStatus: 503 });
    expect(await emailHashesOf(5550001)).toEqual([]);
  });

  it("connects without emails when GitHub won't list them", async () => {
    await connected({ emailsStatus: 403 });
    expect(await emailHashesOf(5550001)).toEqual([]);
  });

  it("refuses to run without a usable EMAIL_HASH_KEY", async () => {
    fakeGitHub({});
    const res = await app.request(
      "http://worker.test/accounts/connect",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ githubToken: TOKEN }),
      }),
      { ...workerEnv, EMAIL_HASH_KEY: "short" },
    );
    await expectError(res, 500, "internal");
    expect(await rows("SELECT * FROM accounts")).toHaveLength(0);
  });

  it("requires App Check", async () => {
    fakeGitHub({});
    const res = await call("POST", "/accounts/connect", {
      body: { githubToken: TOKEN },
      appCheck: false,
    });
    await expectError(res, 401, "appCheckFailed");
    expect(githubCalls()).toBe(0);
  });

  it("refuses an invalid App Check token", async () => {
    fakeGitHub({});
    const res = await app.request(
      "http://worker.test/accounts/connect",
      {
        method: "POST",
        headers: {
          "content-type": "application/json",
          "X-Firebase-AppCheck": "not-a-jwt",
        },
        body: JSON.stringify({ githubToken: TOKEN }),
      },
      workerEnv,
    );
    await expectError(res, 401, "appCheckFailed");
  });

  it("refuses a body that fails validation", async () => {
    fakeGitHub({});
    await expectError(
      await call("POST", "/accounts/connect", { body: { githubToken: "" } }),
      400,
      "invalidRequest",
    );
    await expectError(
      await call("POST", "/accounts/connect", { body: { token: TOKEN } }),
      400,
      "invalidRequest",
    );
    await expectError(
      await call("POST", "/accounts/connect", { rawBody: "{not json" }),
      400,
      "invalidRequest",
    );
    expect(githubCalls()).toBe(0);
  });
});

// --- Refresh ----------------------------------------------------------------

describe("POST /accounts/:id/refresh", () => {
  it("follows a rename, keeping the ID and the key", async () => {
    const { linkKey } = await connected();
    fakeGitHub({
      user: { id: 5550001, login: "octo-renamed" },
      installations: [70000002, 70000010],
      emails: [{ email: "new@example.com", verified: true }],
    });

    const res = await refresh(5550001, linkKey);
    expect(res.status).toBe(200);
    const body = refreshResponseSchema.parse(await res.json());
    expect(body.account).toEqual({
      id: 5550001,
      login: "octo-renamed",
      state: "active",
    });

    const [account] = await rows<{ login: string }>(
      "SELECT login FROM accounts WHERE id = 5550001",
    );
    expect(account?.login).toBe("octo-renamed");
    expect(await installationsOf(5550001)).toEqual([70000002, 70000010]);
    expect(await emailHashesOf(5550001)).toEqual(
      await emailHashes(EMAIL_KEY, ["new@example.com"]),
    );

    // Still the same key.
    fakeGitHub({ user: { id: 5550001, login: "octo-renamed" } });
    expect((await refresh(5550001, linkKey)).status).toBe(200);
  });

  it("keeps the stored email hashes when GitHub won't list emails", async () => {
    const { linkKey } = await connected();
    const before = await emailHashesOf(5550001);
    fakeGitHub({ emailsStatus: 404 });
    expect((await refresh(5550001, linkKey)).status).toBe(200);
    expect(await emailHashesOf(5550001)).toEqual(before);
    expect(before).toHaveLength(2);
  });

  it("refuses a key that isn't the account's, before asking GitHub", async () => {
    await connected();
    fakeGitHub({});
    await expectError(await refresh(5550001, newLinkKey()), 401, "badLinkKey");
    await expectError(await refresh(42, newLinkKey()), 401, "badLinkKey");
    expect(githubCalls()).toBe(0);
  });

  it("refuses another account's key", async () => {
    const mine = await connected();
    const theirs = await connected({
      user: { id: 5550002, login: "repo-owner" },
    });
    fakeGitHub({ user: { id: 5550002, login: "repo-owner" } });
    await expectError(
      await refresh(mine.account.id, theirs.linkKey),
      401,
      "badLinkKey",
    );
  });

  it("refuses a token that belongs to another account, changing nothing", async () => {
    const { linkKey } = await connected();
    fakeGitHub({
      user: { id: 5550002, login: "repo-owner" },
      installations: [70000010],
    });
    await expectError(
      await refresh(5550001, linkKey),
      401,
      "githubTokenInvalid",
    );
    expect(await installationsOf(5550001)).toEqual([70000002, 70000011]);
  });

  it("refuses a token another App issued, changing nothing", async () => {
    const { linkKey } = await connected();
    const before = await everythingStored();
    fakeGitHub(FROM_ANOTHER_APP);
    await expectError(
      await refresh(5550001, linkKey),
      401,
      "githubTokenInvalid",
    );
    expect(githubPaths()).toEqual([CHECK_PATH]);
    expect(await everythingStored()).toBe(before);
  });

  it("answers githubUnreachable when the check can't be reached, changing nothing", async () => {
    const { linkKey } = await connected();
    const before = await everythingStored();
    fakeGitHub(UNREACHABLE);
    await expectError(
      await refresh(5550001, linkKey),
      502,
      "githubUnreachable",
    );
    expect(await everythingStored()).toBe(before);
  });

  it("refuses a token GitHub rejects after the check", async () => {
    const { linkKey } = await connected();
    fakeGitHub({ installationsStatus: 401 });
    await expectError(
      await refresh(5550001, linkKey),
      401,
      "githubTokenInvalid",
    );
  });

  it("drops every installation and marks the account when the token reaches none", async () => {
    const { linkKey } = await connected();
    fakeGitHub({ installations: [] });
    await expectError(await refresh(5550001, linkKey), 422, "appNotInstalled");
    expect(await installationsOf(5550001)).toEqual([]);
    const [account] = await rows<{ state: string }>(
      "SELECT state FROM accounts WHERE id = 5550001",
    );
    expect(account?.state).toBe("needsReconnect");
    // The key still works, so the device can reconnect.
    expect(await count("link_keys", 5550001)).toBe(1);
  });

  it("refreshes without emails when GitHub fails to list them", async () => {
    const { linkKey } = await connected();
    const before = await emailHashesOf(5550001);
    fakeGitHub({ emailsStatus: 502 });
    expect((await refresh(5550001, linkKey)).status).toBe(200);
    expect(await emailHashesOf(5550001)).toEqual(before);
  });

  it("leaves nothing behind when the account is removed while GitHub is asked", async () => {
    const { linkKey } = await connected();
    fakeGitHub({
      beforeCheck: async () => {
        await env.DB.batch(
          [...ACCOUNT_TABLES, "accounts"].map((t) =>
            env.DB.prepare(
              `DELETE FROM ${t} WHERE ${t === "accounts" ? "id" : "account_id"} = 5550001`,
            ),
          ),
        );
      },
    });
    await expectError(await refresh(5550001, linkKey), 401, "badLinkKey");
    expect(await everythingStored()).toBe("[[],[],[],[],[],[],[]]");
  });

  it("requires App Check", async () => {
    const { linkKey } = await connected();
    const res = await call("POST", "/accounts/5550001/refresh", {
      body: { githubToken: TOKEN },
      keys: linkKey,
      appCheck: false,
    });
    await expectError(res, 401, "appCheckFailed");
  });

  it("refuses a request that fails validation", async () => {
    const { linkKey } = await connected();
    fakeGitHub({});
    await expectError(
      await call("POST", "/accounts/5550001/refresh", {
        body: {},
        keys: linkKey,
      }),
      400,
      "invalidRequest",
    );
    await expectError(
      await call("POST", "/accounts/5550001/refresh", {
        body: { githubToken: TOKEN },
      }),
      400,
      "invalidRequest",
    );
    await expectError(
      await call("POST", "/accounts/5550001/refresh", {
        body: { githubToken: TOKEN },
        keys: "not-a-key",
      }),
      400,
      "invalidRequest",
    );
    await expectError(
      await call("POST", "/accounts/octo/refresh", {
        body: { githubToken: TOKEN },
        keys: linkKey,
      }),
      400,
      "invalidRequest",
    );
    expect(githubCalls()).toBe(0);
  });
});

// --- Remove -------------------------------------------------------------------

describe("DELETE /accounts/:id", () => {
  async function seedDeviceAndLog(accountId: number, deviceId: string) {
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO devices (device_id, push_token, environment, created_at, updated_at)
         VALUES (?1, ?2, 'production', 0, 0)`,
      ).bind(deviceId, deviceId.replace(/-/g, "").padEnd(64, "a")),
      env.DB.prepare(
        "INSERT INTO device_accounts (device_id, account_id) VALUES (?1, ?2)",
      ).bind(deviceId, accountId),
      env.DB.prepare(
        `INSERT INTO commit_log (account_id, commit_id, repo, branch, default_branch, received_at, written_at)
         VALUES (?1, 'abcdef012345', 'octo-shipper/hello-world', 'main', 'main', 0, 0)`,
      ).bind(accountId),
    ]);
  }

  it("deletes every key, link, installation, email hash and log row, and the key stops working", async () => {
    const first = await connected();
    const second = await connected();
    const other = await connected({
      user: { id: 5550002, login: "repo-owner" },
    });
    const deviceA = "0f8fad5b-d9cb-469f-a165-70867728950e";
    const deviceB = "7c9e6679-7425-40de-944b-e07fc1f90ae7";
    await seedDeviceAndLog(5550001, deviceA);
    await seedDeviceAndLog(5550002, deviceB);

    const res = await remove(5550001, first.linkKey);
    expect(res.status).toBe(204);
    expect(await res.text()).toBe("");

    for (const table of [
      "link_keys",
      "device_accounts",
      "account_installations",
      "account_emails",
      "commit_log",
    ]) {
      expect(await count(table, 5550001)).toBe(0);
    }
    expect(
      await rows("SELECT * FROM accounts WHERE id = 5550001"),
    ).toHaveLength(0);

    // Neither of its keys works any more.
    fakeGitHub({});
    await expectError(await refresh(5550001, first.linkKey), 401, "badLinkKey");
    await expectError(
      await refresh(5550001, second.linkKey),
      401,
      "badLinkKey",
    );
    await expectError(await remove(5550001, second.linkKey), 401, "badLinkKey");

    // The other account, and the device itself, are untouched.
    expect(await count("link_keys", 5550002)).toBe(1);
    expect(await count("device_accounts", 5550002)).toBe(1);
    expect(await count("commit_log", 5550002)).toBe(1);
    expect(await rows("SELECT * FROM devices")).toHaveLength(2);
    fakeGitHub({ user: { id: 5550002, login: "repo-owner" } });
    expect((await refresh(5550002, other.linkKey)).status).toBe(200);
  });

  it("knows every table that names an account", async () => {
    const tables = await rows<{ name: string }>(
      `SELECT m.name FROM sqlite_master m, pragma_table_info(m.name) p
        WHERE m.type = 'table' AND p.name = 'account_id' ORDER BY m.name`,
    );
    expect(tables.map((t) => t.name)).toEqual([...ACCOUNT_TABLES].sort());
  });

  it("issues a fresh key when the account connects again", async () => {
    const before = await connected();
    expect((await remove(5550001, before.linkKey)).status).toBe(204);
    const after = await connected();
    expect(after.linkKey).not.toBe(before.linkKey);
    expect(await count("link_keys", 5550001)).toBe(1);
  });

  describe("finishing a removal made earlier (#419)", () => {
    const REMOVED_AT = 1797350531;
    const deviceA = "0f8fad5b-d9cb-469f-a165-70867728950e";

    /** Makes it look as if every key so far was made at `time`. */
    async function keysMadeAt(time: number) {
      await env.DB.prepare("UPDATE link_keys SET created_at = ?1")
        .bind(time)
        .run();
    }

    async function expectKept(keys: number) {
      expect(await count("link_keys", 5550001)).toBe(keys);
      for (const table of ["device_accounts", "commit_log"]) {
        expect(await count(table, 5550001)).toBe(1);
      }
      expect(await count("account_installations", 5550001)).toBe(2);
      expect(await count("account_emails", 5550001)).toBe(2);
      expect(await rows("SELECT * FROM accounts")).toHaveLength(1);
    }

    it("deletes an account last connected before it, or at that second", async () => {
      for (const madeAt of [REMOVED_AT - 60, REMOVED_AT]) {
        const { linkKey } = await connected();
        await keysMadeAt(madeAt);
        const res = await remove(5550001, linkKey, REMOVED_AT);
        expect(res.status).toBe(204);
        for (const table of ACCOUNT_TABLES) {
          expect(await count(table, 5550001)).toBe(0);
        }
        expect(await rows("SELECT * FROM accounts")).toHaveLength(0);
      }
    });

    it("keeps all of an account connected again since, whichever key asks", async () => {
      const old = await connected();
      await keysMadeAt(REMOVED_AT - 60);
      const again = await connected();
      await seedDeviceAndLog(5550001, deviceA);

      for (const key of [old.linkKey, again.linkKey]) {
        await expectError(
          await remove(5550001, key, REMOVED_AT),
          409,
          "conflict",
        );
        await expectKept(2);
      }
      fakeGitHub({});
      expect((await refresh(5550001, old.linkKey)).status).toBe(200);
      expect((await refresh(5550001, again.linkKey)).status).toBe(200);
    });

    it("keeps an account connected again with the key the device held", async () => {
      const { linkKey } = await connected();
      await keysMadeAt(REMOVED_AT - 60);
      expect((await connectAnswer({}, linkKey)).linkKey).toBeUndefined();
      await seedDeviceAndLog(5550001, deviceA);

      await expectError(
        await remove(5550001, linkKey, REMOVED_AT),
        409,
        "conflict",
      );
      await expectKept(1);
    });

    it("doesn't take a refresh, or another account's connect, for connecting again", async () => {
      const { linkKey } = await connected();
      await keysMadeAt(REMOVED_AT - 60);
      expect((await refresh(5550001, linkKey)).status).toBe(200);
      await connected({ user: { id: 5550002, login: "repo-owner" } }, linkKey);

      const res = await remove(5550001, linkKey, REMOVED_AT);
      expect(res.status).toBe(204);
      expect(await count("link_keys", 5550002)).toBe(1);
    });

    it("answers badLinkKey, not conflict, to a key that isn't the account's", async () => {
      await connected();
      await expectError(
        await remove(5550001, newLinkKey(), REMOVED_AT),
        401,
        "badLinkKey",
      );
    });

    it("refuses a time that isn't whole Unix seconds, and deletes nothing", async () => {
      const { linkKey } = await connected();
      for (const time of ["", "yesterday", "1.5", "-1", `${REMOVED_AT}000`]) {
        await expectError(
          await remove(5550001, linkKey, time),
          400,
          "invalidRequest",
        );
      }
      expect(await count("link_keys", 5550001)).toBe(1);
    });
  });

  it("refuses a wrong key and deletes nothing", async () => {
    await connected();
    await expectError(await remove(5550001, newLinkKey()), 401, "badLinkKey");
    expect(await count("link_keys", 5550001)).toBe(1);
    expect(await count("account_installations", 5550001)).toBe(2);
  });

  it("requires App Check", async () => {
    const { linkKey } = await connected();
    const res = await call("DELETE", "/accounts/5550001", {
      keys: linkKey,
      appCheck: false,
    });
    await expectError(res, 401, "appCheckFailed");
    expect(await count("link_keys", 5550001)).toBe(1);
  });

  it("refuses a request without a valid link key header", async () => {
    await connected();
    await expectError(
      await call("DELETE", "/accounts/5550001"),
      400,
      "invalidRequest",
    );
    await expectError(
      await call("DELETE", "/accounts/5550001", { keys: "" }),
      400,
      "invalidRequest",
    );
  });
});

// --- Keyed email hashes -----------------------------------------------------

describe("emailHash", () => {
  it("can't be matched without the secret", async () => {
    const email = "octo@example.com";
    const stored = await emailHash(EMAIL_KEY, email);

    // Someone with only the database tries the obvious hashes of a guess.
    const plain = new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(email)),
    );
    const plainHex = [...plain]
      .map((b) => b.toString(16).padStart(2, "0"))
      .join("");
    expect(stored).not.toBe(plainHex);
    expect(
      await emailHash("another-secret-of-at-least-32-chars!!", email),
    ).not.toBe(stored);

    // With the secret, the same address always matches.
    expect(await emailHash(EMAIL_KEY, email)).toBe(stored);
  });

  it("is an HMAC-SHA256 of the trimmed, lower-cased address", async () => {
    const key = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(EMAIL_KEY),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"],
    );
    const mac = new Uint8Array(
      await crypto.subtle.sign(
        "HMAC",
        key,
        new TextEncoder().encode("octo@example.com"),
      ),
    );
    const expected = [...mac]
      .map((b) => b.toString(16).padStart(2, "0"))
      .join("");
    expect(await emailHash(EMAIL_KEY, "  Octo@Example.COM ")).toBe(expected);
  });

  it("refuses a missing or short secret", async () => {
    await expect(emailHash("", "a@b.c")).rejects.toThrow();
    await expect(emailHash("x".repeat(31), "a@b.c")).rejects.toThrow();
  });

  it("drops repeats", async () => {
    const hashes = await emailHashes(EMAIL_KEY, ["a@b.c", "A@B.C", "d@e.f"]);
    expect(hashes).toHaveLength(2);
  });
});
