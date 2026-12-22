/**
 * Linked GitHub accounts (#89): connect, refresh and remove.
 *
 *   POST   /accounts/connect       GitHub user token → account + new link key,
 *                                   unless the device holds one already
 *   POST   /accounts/:id/refresh   fresh user token + link key → account
 *   DELETE /accounts/:id           link key → 204; every trace of it is gone,
 *                                   unless it was connected after ?removedAt
 *
 * GitHub is never the user's identity here: an account is a source of
 * commits, linked to whichever devices hold one of its link keys. The Worker
 * takes only a token the Shipped GitHub App issued, learns who it belongs to,
 * which of the App's installations it reaches and its verified emails, then
 * forgets the token. Every route checks App Check, validates with the
 * contract's schemas and answers errors with the contract's error body.
 */

import { Hono, type Context } from "hono";
import { expandIPv6 } from "hono/utils/ipaddr";

import { requireAppCheck, type AppCheckEnv } from "./app-check";
import {
  LINK_KEYS_HEADER,
  connectRequestSchema,
  refreshRequestSchema,
  removeQuerySchema,
  type Account,
  type ConnectResponse,
  type ErrorCode,
  type RefreshResponse,
} from "./contract";
import { placeholders, rateLimited, withinLimit } from "./devices";
import { emailHashes } from "./email-hash";
import type { Env } from "./env";
import { contractError, parseBody, parseLinkKeys, unixNow } from "./errors";
import {
  checkUserToken,
  fetchAccessibleInstallationIds,
  fetchVerifiedEmails,
  type GitHubFailureReason,
  type GitHubUser,
} from "./github-api";
import {
  accountHasKey,
  hashLinkKey,
  insertKeyStatement,
  newLinkKey,
} from "./link-keys";

type Ctx = Context<AppCheckEnv>;

// ---------------------------------------------------------------------------
// Routes
// ---------------------------------------------------------------------------

export const accounts = new Hono<AppCheckEnv>();

accounts.use("*", requireAppCheck);

accounts.onError((err, c) => {
  console.error("accounts: unhandled", err);
  return contractError(c, "internal");
});

accounts.post("/connect", async (c) => {
  // Every connect spends the GitHub quota all accounts share, and nothing but
  // App Check comes before it, so one caller only gets so many (#460).
  if (!(await withinLimit(c.env.CONNECT_RATE_LIMIT, connectLimitKey(c)))) {
    return rateLimited(c);
  }
  const body = await parseBody(c, connectRequestSchema);
  if (!body.ok) return body.response;
  const held = heldKeys(c);
  if (held === null) return contractError(c, "invalidRequest", "link keys");

  const github = await askGitHub(c.env, body.data.githubToken);
  if (!github.ok) return contractError(c, github.code, github.message);
  const { user } = github;
  if (github.installationIds.length === 0) return refuseUninstalled(c, user.id);

  const now = unixNow();
  const linkKey = newLinkKey();
  const [keyHash, heldHashes, hashes] = await Promise.all([
    hashLinkKey(linkKey),
    Promise.all(held.map(hashLinkKey)),
    hashEmails(c.env, github.emails),
  ]);
  const db = c.env.DB;
  const [, keyAdded] = await db.batch([
    // Connecting again keeps the account's other keys working, and clears a
    // "needs reconnecting" mark: GitHub has just vouched for it again.
    db
      .prepare(
        `INSERT INTO accounts (id, login, state, created_at, updated_at)
         VALUES (?1, ?2, 'active', ?3, ?3)
         ON CONFLICT (id) DO UPDATE SET
           login      = excluded.login,
           state      = 'active',
           updated_at = excluded.updated_at`,
      )
      .bind(user.id, user.login, now),
    insertKeyUnlessHeld(db, user.id, keyHash, heldHashes, now),
    // Every key says when the account was last connected, which is what a
    // removal made earlier is checked against (`removeAccount`).
    db
      .prepare("UPDATE link_keys SET created_at = ?2 WHERE account_id = ?1")
      .bind(user.id, now),
    ...replaceGitHubRows(db, user.id, github.installationIds, hashes),
  ]);

  const response: ConnectResponse = keyAdded?.meta.changes
    ? { account: active(user), linkKey }
    : { account: active(user) };
  // The answer can carry a secret: keep it out of every cache.
  c.header("cache-control", "no-store");
  return c.json(response, 200);
});

accounts.post("/:id/refresh", async (c) => {
  const body = await parseBody(c, refreshRequestSchema);
  if (!body.ok) return body.response;
  // The key is checked before GitHub is asked anything, so the route can't
  // be used to test tokens.
  const auth = await authorize(c);
  if (!auth.ok) return auth.response;
  const { id } = auth;

  const github = await askGitHub(c.env, body.data.githubToken);
  if (!github.ok) return contractError(c, github.code, github.message);
  const { user } = github;
  if (user.id !== id) {
    return contractError(
      c,
      "githubTokenInvalid",
      "token is for another account",
    );
  }
  if (github.installationIds.length === 0) return refuseUninstalled(c, id);

  const hashes = await hashEmails(c.env, github.emails);
  const db = c.env.DB;
  const [updated] = await db.batch([
    // The ID is the key, so a renamed account keeps its row and its keys.
    db
      .prepare(
        `UPDATE accounts SET login = ?2, state = 'active', updated_at = ?3
          WHERE id = ?1`,
      )
      .bind(id, user.login, unixNow()),
    ...replaceGitHubRows(db, id, github.installationIds, hashes),
  ]);
  // Removed while GitHub was being asked: the guarded inserts wrote nothing.
  if (!updated?.meta.changes) {
    return contractError(c, "badLinkKey", "account removed");
  }

  const response: RefreshResponse = { account: active(user) };
  return c.json(response, 200);
});

accounts.delete("/:id", async (c) => {
  const query = removeQuerySchema.safeParse(c.req.query());
  if (!query.success) return contractError(c, "invalidRequest", "query");
  const auth = await authorize(c);
  if (!auth.ok) return auth.response;
  const removed = await removeAccount(
    c.env.DB,
    auth.id,
    query.data.removedAt ?? null,
  );
  return removed
    ? c.body(null, 204)
    : contractError(c, "conflict", "connected after the removal");
});

/**
 * The `:id` account, once one of the Shipped-Link-Keys is its key. An
 * unknown account answers `badLinkKey` like a wrong key, so a caller can't
 * tell which IDs are connected.
 */
async function authorize(
  c: Ctx,
): Promise<{ ok: true; id: number } | { ok: false; response: Response }> {
  const id = parseAccountId(c);
  const keys = parseLinkKeys(c);
  if (id === null || keys === null) {
    return {
      ok: false,
      response: contractError(c, "invalidRequest", "account id or link key"),
    };
  }
  if (!(await accountHasKey(c.env.DB, id, keys))) {
    return {
      ok: false,
      response: contractError(c, "badLinkKey", "unknown link key"),
    };
  }
  return { ok: true, id };
}

/**
 * The link keys a connect was sent: none without the header, or null when
 * the header is malformed. They're only compared with the keys of the
 * account the GitHub token belongs to, so a key never picks the account.
 */
function heldKeys(c: Ctx): readonly string[] | null {
  return c.req.header(LINK_KEYS_HEADER) === undefined ? [] : parseLinkKeys(c);
}

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

/**
 * Stores the new key's hash for `accountId`, unless one of `heldHashes`
 * (the keys the device sent) is already that account's: then the device
 * keeps the key it has, and no key is made that nobody holds (#317). It
 * runs in the connect's batch, after the account's row, so a removal
 * between the two can't leave the account with no key at all; that's why it
 * doesn't ask `accountHasKey` first. A lookup by hash, like `accountForKey`'s.
 */
function insertKeyUnlessHeld(
  db: D1Database,
  accountId: number,
  keyHash: string,
  heldHashes: readonly string[],
  now: number,
): D1PreparedStatement {
  if (heldHashes.length === 0) {
    return insertKeyStatement(db, accountId, keyHash, now);
  }
  const held = placeholders(heldHashes.length, 4);
  return db
    .prepare(
      `INSERT INTO link_keys (key_hash, account_id, created_at)
       SELECT ?1, ?2, ?3
        WHERE NOT EXISTS (SELECT 1 FROM link_keys
                           WHERE account_id = ?2 AND key_hash IN (${held}))`,
    )
    .bind(keyHash, accountId, now, ...heldHashes);
}

/**
 * Every table with an `account_id` column. Removing an account deletes its
 * rows from each, then the account itself. (The schema's ON DELETE CASCADE
 * would too; this doesn't depend on D1 enforcing it.)
 */
export const ACCOUNT_TABLES = [
  "commit_log",
  "device_accounts",
  "account_installations",
  "account_emails",
  "link_keys",
] as const;

/**
 * Deletes the account and everything that names it, in one transaction:
 * every link key (so copies of an old key stop working at once), its device
 * links, installations, email hashes and log rows.
 *
 * With `removedAt`, when an earlier removal was made, it deletes nothing and
 * answers false if the account was connected after that (#419). Each
 * statement checks for itself, in one transaction, so a connect that arrives
 * meanwhile comes wholly before the removal, which then does nothing, or
 * wholly after it.
 */
async function removeAccount(
  db: D1Database,
  id: number,
  removedAt: number | null,
): Promise<boolean> {
  // Without a time (NULL), no key is newer. Once the keys are deleted none
  // is either, so the account's own row, deleted last, goes with them.
  const connectedSince =
    "EXISTS (SELECT 1 FROM link_keys WHERE account_id = ?1 AND created_at > ?2)";
  const [check] = await db.batch<{ refused: number }>([
    db.prepare(`SELECT ${connectedSince} AS refused`).bind(id, removedAt),
    ...ACCOUNT_TABLES.map((t) =>
      db
        .prepare(
          `DELETE FROM ${t} WHERE account_id = ?1 AND NOT ${connectedSince}`,
        )
        .bind(id, removedAt),
    ),
    db
      .prepare(`DELETE FROM accounts WHERE id = ?1 AND NOT ${connectedSince}`)
      .bind(id, removedAt),
  ]);
  return !check?.results[0]?.refused;
}

/**
 * Replaces what GitHub vouched for: the account's installations, and its
 * email hashes unless they're null (GitHub wouldn't list the emails, so the
 * stored ones are kept).
 */
function replaceGitHubRows(
  db: D1Database,
  accountId: number,
  installationIds: readonly number[],
  emailHashes: readonly string[] | null,
): D1PreparedStatement[] {
  const replace = (
    table: string,
    column: string,
    values: readonly unknown[],
  ) => [
    db.prepare(`DELETE FROM ${table} WHERE account_id = ?1`).bind(accountId),
    ...values.map((v) =>
      db
        .prepare(
          // Only while the account exists, so a refresh that races a removal
          // can't leave rows behind for an account that is gone.
          `INSERT INTO ${table} (account_id, ${column})
           SELECT ?1, ?2 WHERE EXISTS (SELECT 1 FROM accounts WHERE id = ?1)`,
        )
        .bind(accountId, v),
    ),
  ];
  return [
    ...replace("account_installations", "installation_id", installationIds),
    ...(emailHashes === null
      ? []
      : replace("account_emails", "email_hash", emailHashes)),
  ];
}

function hashEmails(
  env: Env,
  emails: readonly string[] | null,
): Promise<string[] | null> {
  return emails === null
    ? Promise.resolve(null)
    : emailHashes(env.EMAIL_HASH_KEY, emails);
}

// ---------------------------------------------------------------------------
// GitHub
// ---------------------------------------------------------------------------

type GitHubAnswer =
  | {
      readonly ok: true;
      readonly user: GitHubUser;
      readonly installationIds: readonly number[];
      /** Null when GitHub wouldn't list them; the stored hashes are kept. */
      readonly emails: readonly string[] | null;
    }
  | { readonly ok: false; readonly code: ErrorCode; readonly message: string };

/**
 * Who the token belongs to, the Shipped installations it reaches (possibly
 * none) and its verified emails. GitHub is first asked whether Shipped's App
 * issued the token; if not, nothing else is asked, so another App's token
 * proves nothing about its user and never gets as far as the installations,
 * which would be the other App's (#388). The emails are optional: if GitHub
 * won't or can't list them, `emails` is null and the stored hashes are kept.
 */
async function askGitHub(env: Env, token: string): Promise<GitHubAnswer> {
  const user = await checkUserToken(env, token);
  if (!user.ok) return refusal(user.reason);

  const [installations, emails] = await Promise.all([
    fetchAccessibleInstallationIds(token),
    fetchVerifiedEmails(token),
  ]);
  if (!emails.ok && emails.reason === "unauthorized") {
    return refusal(emails.reason);
  }
  if (!installations.ok) return refusal(installations.reason);
  const listed = emails.ok ? emails.data : null;
  if (listed === null) {
    console.warn("accounts: GitHub did not list the account's emails");
  }
  return {
    ok: true,
    user: user.data,
    installationIds: [...installations.data],
    emails: listed,
  };
}

/** The error for a token GitHub refused, or for no usable answer from it. */
function refusal(reason: GitHubFailureReason): GitHubAnswer {
  return reason === "unauthorized"
    ? {
        ok: false,
        code: "githubTokenInvalid",
        message: "GitHub refused the token",
      }
    : {
        ok: false,
        code: "githubUnreachable",
        message: "GitHub lookup failed",
      };
}

/**
 * GitHub vouched for the token, but it reaches no installation: an account
 * the App can't read would never count a commit, so it's refused. If the
 * account is already linked, it has lost every installation it had: they're
 * dropped and it is marked for reconnecting (devices read it as
 * `appNotInstalled`), so no repo it can no longer reach keeps sending it
 * commits.
 */
async function refuseUninstalled(c: Ctx, accountId: number): Promise<Response> {
  const db = c.env.DB;
  await db.batch([
    db
      .prepare("DELETE FROM account_installations WHERE account_id = ?1")
      .bind(accountId),
    db
      .prepare(
        "UPDATE accounts SET state = 'needsReconnect', updated_at = ?2 WHERE id = ?1",
      )
      .bind(accountId, unixNow()),
  ]);
  return contractError(c, "appNotInstalled", "no installation");
}

// ---------------------------------------------------------------------------
// Parsing
// ---------------------------------------------------------------------------

/** The `:id` path parameter as a GitHub user ID, or null. */
function parseAccountId(c: Ctx): number | null {
  const raw = c.req.param("id") ?? "";
  if (!/^[1-9][0-9]{0,15}$/.test(raw)) return null;
  const id = Number(raw);
  return Number.isSafeInteger(id) ? id : null;
}

/**
 * What a connect is limited by: the network it came from, since it names no
 * device and its token is unproven. Cloudflare sets the header on every
 * request; any without it share one count.
 */
function connectLimitKey(c: Ctx): string {
  return `connect:${network(c.req.header("cf-connecting-ip") ?? "unknown")}`;
}

/**
 * An IPv4 address as it is, and an IPv6 one's first 56 bits: a home line is
 * often given that much, so one caller there can use any address under them.
 */
function network(ip: string): string {
  if (!ip.includes(":") || ip.includes(".")) return ip;
  // Expanded, every group is four digits: three groups and half the fourth.
  return `${expandIPv6(ip).slice(0, 17)}00::/56`;
}

function active(user: GitHubUser): Account {
  return { id: user.id, login: user.login, state: "active" };
}
