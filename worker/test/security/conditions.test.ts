/**
 * The security review's tests (#132, docs/findings/security.md): the four
 * conditions the architecture's "Security check of linked accounts" sets,
 * and the rows of its threat table the Worker answers, each driven end to
 * end through the Worker's own routes and webhook, with GitHub and APNs
 * faked at the network.
 *
 * Each condition's test fails if the condition is taken out of the code:
 * the findings say how each was checked that way.
 */

import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../../src/index";
import { ACCOUNT_TABLES } from "../../src/accounts";
import { APNS_HOSTS, _resetApnsJwtCache } from "../../src/apns";
import { _resetJwksCacheForTests } from "../../src/app-check";
import {
  LINK_KEYS_HEADER,
  PUSH_PAYLOAD_KEY,
  connectResponseSchema,
  logResponseSchema,
  pushPayloadSchema,
  registerResponseSchema,
  type PushPayload,
} from "../../src/contract";
import { normalizeEmail } from "../../src/email-hash";
import type { Env } from "../../src/env";
import { hex } from "../../src/bytes";
import {
  appCheckJwksHandler,
  expectError,
  installP8IntoEnv,
  makeTestP8,
  mockFetch,
  resetDb,
  signWebhook,
  withValidAppCheck,
  type FetchMockHandle,
} from "../helpers";

// --- People and places ------------------------------------------------------

const OCTO = { id: 5550001, login: "octo-shipper" };
const OTHER = { id: 5550002, login: "repo-owner" };
const TEAMMATE = { id: 5550003, login: "org-admin" };
const PERSONAL = 70000002;
const ORG = 70000011;
const WORK_EMAIL = "Octo@Work.example";
/** Another GitHub App that Octo signed in to, and where it's installed. */
const OTHER_APP = "Iv23liANOTHERAPP";
const OTHER_APPS_INSTALLATION = 80000001;
const EMAIL_KEY = "security-review-email-key-0123456789";

// --- A fake GitHub and APNs -------------------------------------------------

/** What the fake GitHub says about whoever's token is presented. */
interface GitHubUser {
  /** The client ID of the GitHub App that issued the token. */
  app: string;
  user: { id: number; login: string };
  installations: number[];
  emails: string[];
}

/** Tokens the fake GitHub knows, by token. Any other is refused. */
let tokens = new Map<string, GitHubUser>();
let handle: FetchMockHandle | null = null;
let workerEnv: Env = env;
const allow: RateLimit = { limit: () => Promise.resolve({ success: true }) };

beforeEach(async () => {
  await resetDb();
  _resetApnsJwtCache();
  _resetJwksCacheForTests();
  installP8IntoEnv(await makeTestP8());
  workerEnv = {
    ...env,
    EMAIL_HASH_KEY: EMAIL_KEY,
    REGISTER_RATE_LIMIT: allow,
    LOG_RATE_LIMIT: allow,
  };
  tokens = new Map([
    [
      "ghu_octo",
      {
        app: env.GITHUB_CLIENT_ID,
        user: OCTO,
        installations: [PERSONAL, ORG],
        emails: [WORK_EMAIL],
      },
    ],
    [
      "ghu_other",
      {
        app: env.GITHUB_CLIENT_ID,
        user: OTHER,
        installations: [PERSONAL],
        emails: ["other@example.com"],
      },
    ],
  ]);
  handle = mockFetch(
    appCheckJwksHandler(async (req) => {
      const url = new URL(req.url);
      if (url.hostname !== "api.github.com") {
        return new Response(null, { status: 200 }); // APNs takes it
      }
      const checkedApp = /^\/applications\/([^/]+)\/token$/.exec(
        url.pathname,
      )?.[1];
      if (checkedApp !== undefined) {
        const { access_token } = await req.json<{ access_token: string }>();
        const checked = tokens.get(access_token);
        // GitHub answers the same for no token and another App's.
        return checked?.app === checkedApp
          ? Response.json({
              app: { client_id: checkedApp },
              user: checked.user,
            })
          : Response.json({ message: "Not Found" }, { status: 404 });
      }
      const token = req.headers.get("authorization")?.replace(/^Bearer /, "");
      const who = token === undefined ? undefined : tokens.get(token);
      if (who === undefined) {
        return Response.json({ message: "Bad credentials" }, { status: 401 });
      }
      switch (url.pathname) {
        case "/user/installations":
          return Response.json({
            total_count: who.installations.length,
            installations: who.installations.map((id) => ({ id })),
          });
        case "/user/emails":
          return Response.json(
            who.emails.map((email) => ({ email, verified: true })),
          );
        default:
          return new Response("unexpected", { status: 500 });
      }
    }),
  );
});

afterEach(() => {
  handle?.restore();
  handle = null;
});

/** What APNs was asked to deliver, by push token. */
function pushed(): { token: string; payload: PushPayload }[] {
  return (handle?.calls ?? [])
    .filter((c) => c.url.startsWith(APNS_HOSTS.production))
    .map((c) => {
      const body = JSON.parse(c.body ?? "{}") as Record<string, unknown>;
      return {
        token: c.url.split("/").at(-1) ?? "",
        payload: pushPayloadSchema.parse(body[PUSH_PAYLOAD_KEY]),
      };
    });
}

/** Forgets what APNs was asked so far. */
function clearCalls(): void {
  (handle?.calls as unknown[] | undefined)?.splice(0);
}

// --- The routes -------------------------------------------------------------

async function call(
  method: string,
  path: string,
  opts: { body?: unknown; keys?: readonly string[]; env?: Env } = {},
): Promise<Response> {
  const headers: Record<string, string> = {};
  if (opts.body !== undefined) headers["content-type"] = "application/json";
  if (opts.keys !== undefined) headers[LINK_KEYS_HEADER] = opts.keys.join(",");
  const init: RequestInit = {
    method,
    headers,
    body: opts.body === undefined ? null : JSON.stringify(opts.body),
  };
  return app.request(
    `http://worker.test${path}`,
    await withValidAppCheck(init),
    opts.env ?? workerEnv,
  );
}

/**
 * Connects with `token`, holding no key of the account, and answers the new
 * link key the Worker must then issue.
 */
async function connect(token: string): Promise<string> {
  const res = await call("POST", "/accounts/connect", {
    body: { githubToken: token },
  });
  expect(res.status).toBe(200);
  const { linkKey } = connectResponseSchema.parse(await res.json());
  if (linkKey === undefined) throw new Error("connect issued no new key");
  return linkKey;
}

function deviceId(n: number): string {
  return `00000000-0000-4000-8000-${n.toString().padStart(12, "0")}`;
}

function pushToken(n: number): string {
  return n.toString(16).padStart(64, "d");
}

/** Registers device `n` with `keys`; answers each key's result status. */
async function register(n: number, keys: readonly string[]) {
  const res = await call("POST", "/device/register", {
    body: {
      deviceId: deviceId(n),
      pushToken: pushToken(n),
      environment: "production",
      linkKeys: keys,
    },
  });
  expect(res.status).toBe(200);
  return registerResponseSchema
    .parse(await res.json())
    .results.map((r) => (r.status === "linked" ? "linked" : r.code));
}

/** The log as `keys` read it: its commit IDs, or the error code. */
async function readLog(keys: readonly string[]): Promise<string[] | string> {
  const res = await call("GET", "/log", { keys });
  const body = await res.json<{ code?: string }>();
  if (res.status !== 200) return body.code ?? String(res.status);
  return logResponseSchema.parse(body).commits.map((c) => c.id);
}

// --- The webhook ------------------------------------------------------------

async function deliver(
  event: string,
  body: unknown,
  opts: { env?: Env } = {},
): Promise<Response> {
  const raw = JSON.stringify(body);
  const waited: Promise<unknown>[] = [];
  const ctx = {
    waitUntil: (p: Promise<unknown>) => waited.push(p),
    passThroughOnException: () => undefined,
    props: {},
  } as unknown as ExecutionContext;
  const res = await app.request(
    "http://worker.test/github/webhook",
    {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-github-event": event,
        "x-github-delivery": crypto.randomUUID(),
        "x-hub-signature-256": await signWebhook(
          raw,
          env.GITHUB_WEBHOOK_SECRET,
        ),
      },
      body: raw,
    },
    opts.env ?? workerEnv,
    ctx,
  );
  await Promise.all(waited);
  return res;
}

/** A 40-character SHA whose commit ID (its first 12) starts `n`. */
function sha(n: number): string {
  return n.toString(16).padStart(12, "0").padEnd(40, "a");
}

/**
 * A push to main of installation `installation`, by `sender`, of one
 * commit authored with `author`.
 */
function push(
  installation: number,
  commit: number,
  author: { email: string; username?: string },
  sender: { id: number; login: string } = TEAMMATE,
) {
  return {
    ref: "refs/heads/main",
    installation: { id: installation },
    repository: { full_name: "octo-org/private-app", default_branch: "main" },
    sender: { ...sender, type: "User" },
    commits: [
      {
        id: sha(commit),
        distinct: true,
        message: `Commit ${commit}`,
        author: { email: author.email, username: author.username ?? null },
      },
    ],
  };
}

/** A push authored by Octo, matched by their GitHub username. */
function octoPush(installation: number, commit: number) {
  return push(
    installation,
    commit,
    { email: `${OCTO.id}+${OCTO.login}@users.noreply.github.com` },
    OCTO,
  );
}

async function rows<T>(sql: string, ...binds: unknown[]): Promise<T[]> {
  return (
    await env.DB.prepare(sql)
      .bind(...binds)
      .all<T>()
  ).results;
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text),
  );
  return hex(new Uint8Array(digest));
}

// --- Condition 1 ------------------------------------------------------------

describe("condition 1: email hashes are keyed", () => {
  it("stores no address, and no hash anyone can test a guess against", async () => {
    await connect("ghu_octo");

    const stored = await rows<{ email_hash: string }>(
      "SELECT email_hash FROM account_emails WHERE account_id = ?1",
      OCTO.id,
    );
    expect(stored).toHaveLength(1);
    const dump = JSON.stringify(
      await Promise.all(
        ["accounts", "account_emails", "link_keys"].map((t) =>
          rows(`SELECT * FROM ${t}`),
        ),
      ),
    ).toLowerCase();
    expect(dump).not.toContain(normalizeEmail(WORK_EMAIL));
    // Someone holding only the database hashes candidate addresses: no
    // unkeyed hash of the right one matches what is stored.
    for (const guess of [WORK_EMAIL, normalizeEmail(WORK_EMAIL)]) {
      expect(stored[0]?.email_hash).not.toBe(await sha256Hex(guess));
    }
  });

  it("matches a commit's address only with the Worker's secret", async () => {
    await connect("ghu_octo");
    // A teammate pushes Octo's commit, which names Octo only by address.
    const byAddress = push(ORG, 1, { email: WORK_EMAIL });

    await deliver("push", byAddress, {
      env: {
        ...workerEnv,
        EMAIL_HASH_KEY: "another-secret-entirely-0123456789",
      },
    });
    expect(await rows("SELECT * FROM commit_sightings")).toEqual([]);

    await deliver("push", byAddress);
    expect(
      await rows<{ account_id: number }>(
        "SELECT account_id FROM commit_sightings",
      ),
    ).toEqual([{ account_id: OCTO.id }]);
  });
});

// --- Condition 2 ------------------------------------------------------------

describe("condition 2: removing an account deletes every key", () => {
  it("cuts off every device and every copy of every key at once", async () => {
    const phone = await connect("ghu_octo");
    const laptop = await connect("ghu_octo"); // another device's own key
    expect(await register(1, [phone])).toEqual(["linked"]);
    expect(await register(2, [laptop])).toEqual(["linked"]);

    const res = await call("DELETE", `/accounts/${OCTO.id}`, { keys: [phone] });
    expect(res.status).toBe(204);

    // The other device's key, and the remover's, are both dead.
    expect(await readLog([laptop])).toBe("badLinkKey");
    expect(await readLog([phone])).toBe("badLinkKey");
    expect(await register(2, [laptop])).toEqual(["badLinkKey"]);
    expect(await register(3, [phone])).toEqual(["badLinkKey"]);
    // No device hears the account's next commit.
    await deliver("push", octoPush(PERSONAL, 2));
    expect(pushed()).toEqual([]);
    expect(
      await rows("SELECT * FROM link_keys WHERE account_id = ?1", OCTO.id),
    ).toEqual([]);
  });

  it("issues a new key on connecting again, and the old ones stay dead", async () => {
    const old = await connect("ghu_octo");
    await call("DELETE", `/accounts/${OCTO.id}`, { keys: [old] });

    const fresh = await connect("ghu_octo");

    expect(fresh).not.toBe(old);
    expect(await readLog([fresh])).toEqual([]);
    expect(await readLog([old])).toBe("badLinkKey");
  });
});

// --- Condition 3 ------------------------------------------------------------

describe("condition 3: links are dropped when access ends", () => {
  it("stops sending an org's commits once the App is uninstalled there", async () => {
    const key = await connect("ghu_octo");
    await register(1, [key]);
    await deliver("push", octoPush(ORG, 1));
    expect(pushed()).toHaveLength(1);
    clearCalls();

    await deliver("installation", {
      action: "deleted",
      installation: { id: ORG },
    });
    await deliver("push", octoPush(ORG, 2));

    expect(pushed()).toEqual([]);
    expect(await readLog([key])).toEqual([sha(1).slice(0, 12)]);
  });

  it("stops sending a co-authored org commit once the user leaves the org", async () => {
    const key = await connect("ghu_octo");
    await register(1, [key]);
    const coAuthored = (n: number) => ({
      ...push(ORG, n, { email: "teammate@example.com" }),
      commits: [
        {
          id: sha(n),
          distinct: true,
          message: `Commit ${n}\n\nCo-authored-by: Octo <${OCTO.id}+${OCTO.login}@users.noreply.github.com>`,
          author: { email: "teammate@example.com", username: TEAMMATE.login },
        },
      ],
    });
    await deliver("push", coAuthored(1));
    expect(pushed()).toHaveLength(1);
    clearCalls();

    await deliver("organization", {
      action: "member_removed",
      installation: { id: ORG },
      membership: { user: { id: OCTO.id } },
    });
    await deliver("push", coAuthored(2));

    // Neither the repo's name nor the message line reaches Octo again.
    expect(pushed()).toEqual([]);
    expect(await readLog([key])).toEqual([sha(1).slice(0, 12)]);
    // The personal installation still counts.
    await deliver("push", octoPush(PERSONAL, 3));
    expect(pushed()).toHaveLength(1);
  });

  it("doesn't let a key holder put the installation back without GitHub", async () => {
    const key = await connect("ghu_octo");
    await deliver("installation", {
      action: "deleted",
      installation: { id: ORG },
    });

    // A refresh with the key and a token GitHub refuses changes nothing.
    const refused = await call("POST", `/accounts/${OCTO.id}/refresh`, {
      body: { githubToken: "ghu_stolen_or_made_up" },
      keys: [key],
    });
    expect(refused.status).toBe(401);
    // Nor does one with another account's token.
    const other = await call("POST", `/accounts/${OCTO.id}/refresh`, {
      body: { githubToken: "ghu_other" },
      keys: [key],
    });
    expect(other.status).toBe(401);
    expect(
      await rows(
        "SELECT installation_id FROM account_installations WHERE account_id = ?1",
        OCTO.id,
      ),
    ).toEqual([{ installation_id: PERSONAL }]);
  });
});

// --- Condition 4 ------------------------------------------------------------

describe("condition 4: a device without iCloud Keychain connects itself", () => {
  it("gets its own key, and the other devices keep working", async () => {
    const phone = await connect("ghu_octo");
    await register(1, [phone]);

    // The iPad has no iCloud Keychain, so it signs in to GitHub itself.
    const ipad = await connect("ghu_octo");
    expect(ipad).not.toBe(phone);
    expect(await register(2, [ipad])).toEqual(["linked"]);

    // Both hear the account's commits, and both can catch up.
    await deliver("push", octoPush(PERSONAL, 1));
    expect(
      pushed()
        .map((p) => p.token)
        .sort(),
    ).toEqual([pushToken(1), pushToken(2)].sort());
    expect(await readLog([phone])).toEqual([sha(1).slice(0, 12)]);
    expect(await readLog([ipad])).toEqual([sha(1).slice(0, 12)]);
    expect(await register(1, [phone])).toEqual(["linked"]);
  });
});

// --- The rest of the threat table ---------------------------------------------

describe("threat: linking an account you don't control", () => {
  /** Octo's token from the other App, which reaches these installations. */
  function signInElsewhere(installations: number[]): string {
    const token = "ghu_octo_elsewhere";
    tokens.set(token, {
      app: OTHER_APP,
      user: OCTO,
      installations,
      emails: [WORK_EMAIL],
    });
    return token;
  }

  /** Every row of every account. */
  async function stored(): Promise<unknown[]> {
    const tables = ["accounts", ...ACCOUNT_TABLES];
    return (
      await Promise.all(tables.map((t) => rows(`SELECT * FROM ${t}`)))
    ).flat();
  }

  it("takes no token of the victim's that another GitHub App issued (#388)", async () => {
    const res = await call("POST", "/accounts/connect", {
      body: { githubToken: signInElsewhere([OTHER_APPS_INSTALLATION]) },
    });

    await expectError(res, 401, "githubTokenInvalid");
    expect(await stored()).toEqual([]);
  });

  // An App installed nowhere would otherwise take away the victim's
  // installations, as a token of Shipped's own that reaches none does.
  it.each([[[OTHER_APPS_INSTALLATION]], [[]]])(
    "leaves a linked account as it was, on connect and refresh (reaching %j)",
    async (installations) => {
      const key = await connect("ghu_octo");
      const before = await stored();
      const body = { githubToken: signInElsewhere(installations) };

      for (const res of [
        await call("POST", "/accounts/connect", { body }),
        await call("POST", `/accounts/${OCTO.id}/refresh`, {
          body,
          keys: [key],
        }),
      ]) {
        await expectError(res, 401, "githubTokenInvalid");
      }
      expect(await stored()).toEqual(before);
    },
  );
});

describe("threat: registering for someone else's commits", () => {
  it("needs their key: a made-up one links nothing and creates no device", async () => {
    await connect("ghu_octo");
    const madeUp = "A".repeat(43);

    expect(await register(1, [madeUp])).toEqual(["badLinkKey"]);
    expect(await readLog([madeUp])).toBe("badLinkKey");
    expect(await rows("SELECT * FROM devices")).toEqual([]);
  });

  it("gives one account's key only that account's commits", async () => {
    await connect("ghu_octo");
    const otherKey = await connect("ghu_other");
    await register(1, [otherKey]);

    await deliver("push", octoPush(PERSONAL, 1));

    expect(pushed()).toEqual([]);
    expect(await readLog([otherKey])).toEqual([]);
  });
});

describe("threat: a key holder adding repos or installations", () => {
  it("takes installations only from GitHub, never from the request", async () => {
    await call("POST", "/accounts/connect", {
      body: { githubToken: "ghu_octo", installationIds: [99999999] },
    });

    expect(
      await rows<{ installation_id: number }>(
        "SELECT installation_id FROM account_installations ORDER BY installation_id",
      ),
    ).toEqual([{ installation_id: PERSONAL }, { installation_id: ORG }]);
  });
});
