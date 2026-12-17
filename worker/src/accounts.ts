/**
 * Linked GitHub accounts (#89): connect, refresh and remove.
 *
 *   POST   /accounts/connect       GitHub user token → account + new link key
 *   POST   /accounts/:id/refresh   fresh user token + link key → account
 *   DELETE /accounts/:id           link key → 204; every trace of it is gone
 *
 * GitHub is never the user's identity here: an account is a source of
 * commits, linked to whichever devices hold one of its link keys. The Worker
 * learns who a token belongs to, which installations of the Shipped GitHub
 * App it reaches and its verified emails, then forgets the token. Every
 * route checks App Check, validates with the contract's schemas and answers
 * errors with the contract's error body.
 */

import { Hono, type Context, type MiddlewareHandler } from "hono";
import type { ContentfulStatusCode } from "hono/utils/http-status";
import type { z } from "zod";

import { verifyAppCheckJwt, FIREBASE_APPCHECK_HEADER } from "./app-check";
import {
  LINK_KEYS_HEADER,
  connectRequestSchema,
  linkKeysHeader,
  refreshRequestSchema,
  type Account,
  type ConnectResponse,
  type ErrorBody,
  type ErrorCode,
  type RefreshResponse,
} from "./contract";
import { emailHashes } from "./email-hash";
import type { Env } from "./env";
import {
  fetchAccessibleInstallationIds,
  fetchUser,
  fetchVerifiedEmails,
  type GitHubUser,
} from "./github-api";
import {
  accountHasKey,
  hashLinkKey,
  insertKeyStatement,
  newLinkKey,
} from "./link-keys";

interface AccountsEnv {
  Bindings: Env;
}
type Ctx = Context<AccountsEnv>;

// ---------------------------------------------------------------------------
// Contract errors
// ---------------------------------------------------------------------------

/** The status each contract error code is sent with (contract/README.md). */
const ERROR_STATUS: Record<ErrorCode, ContentfulStatusCode> = {
  invalidRequest: 400,
  appCheckFailed: 401,
  badLinkKey: 401,
  githubTokenInvalid: 401,
  notFound: 404,
  needsReconnect: 409,
  appNotInstalled: 422,
  rateLimited: 429,
  internal: 500,
  githubUnreachable: 502,
};

/** An error in the contract's body. `message` is for logs, never shown. */
export function contractError(
  c: Context,
  code: ErrorCode,
  message?: string,
): Response {
  const body: ErrorBody = message === undefined ? { code } : { code, message };
  return c.json(body, ERROR_STATUS[code]);
}

/**
 * App Check, answered in the contract's error body. The same verification as
 * `requireAppCheck`, which still answers the OAuth routes in their 0.1 shape.
 */
export const requireAppCheckContract: MiddlewareHandler<AccountsEnv> = async (
  c,
  next,
) => {
  const token = c.req.header(FIREBASE_APPCHECK_HEADER);
  if (!token) return contractError(c, "appCheckFailed", "missing");
  const result = await verifyAppCheckJwt(token, c.env);
  if (!result.ok) {
    console.warn(`app_check_invalid: ${result.reason}`);
    return contractError(c, "appCheckFailed", "invalid");
  }
  await next();
};

// ---------------------------------------------------------------------------
// Routes
// ---------------------------------------------------------------------------

export const accounts = new Hono<AccountsEnv>();

accounts.use("*", requireAppCheckContract);

accounts.onError((err, c) => {
  console.error("accounts: unhandled", err);
  return contractError(c, "internal");
});

accounts.post("/connect", async (c) => {
  const body = await parseBody(c, connectRequestSchema);
  if (!body.ok) return body.response;

  const github = await askGitHub(body.data.githubToken);
  if (!github.ok) return contractError(c, github.code, github.message);
  const { user } = github;
  if (github.installationIds.length === 0) return refuseUninstalled(c, user.id);

  const now = unixNow();
  const linkKey = newLinkKey();
  const [keyHash, hashes] = await Promise.all([
    hashLinkKey(linkKey),
    hashEmails(c.env, github.emails),
  ]);
  const db = c.env.DB;
  await db.batch([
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
    insertKeyStatement(db, user.id, keyHash, now),
    ...replaceGitHubRows(db, user.id, github.installationIds, hashes),
  ]);

  const response: ConnectResponse = { account: active(user), linkKey };
  // The answer carries a secret: keep it out of every cache.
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

  const github = await askGitHub(body.data.githubToken);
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
  const auth = await authorize(c);
  if (!auth.ok) return auth.response;
  await removeAccount(c.env.DB, auth.id);
  return c.body(null, 204);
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

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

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
 */
async function removeAccount(db: D1Database, id: number): Promise<void> {
  await db.batch([
    ...ACCOUNT_TABLES.map((t) =>
      db.prepare(`DELETE FROM ${t} WHERE account_id = ?1`).bind(id),
    ),
    db.prepare("DELETE FROM accounts WHERE id = ?1").bind(id),
  ]);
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
 * none) and its verified emails. The emails are optional: if GitHub won't or
 * can't list them, `emails` is null and the stored hashes are kept.
 */
async function askGitHub(token: string): Promise<GitHubAnswer> {
  const [user, installations, emails] = await Promise.all([
    fetchUser(token),
    fetchAccessibleInstallationIds(token),
    fetchVerifiedEmails(token),
  ]);
  const results = [user, installations, emails];
  if (results.some((r) => !r.ok && r.reason === "unauthorized")) {
    return {
      ok: false,
      code: "githubTokenInvalid",
      message: "GitHub refused the token",
    };
  }
  if (!user.ok || !installations.ok) {
    return {
      ok: false,
      code: "githubUnreachable",
      message: "GitHub lookup failed",
    };
  }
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

/**
 * GitHub vouched for the token, but it reaches no installation: an account
 * the App can't read would never count a commit, so it's refused. If the
 * account is already linked, it has lost every installation it had: they're
 * dropped and it is marked for reconnecting, so no repo it can no longer
 * reach keeps sending it commits.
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

async function parseBody<T>(
  c: Ctx,
  schema: z.ZodType<T>,
): Promise<{ ok: true; data: T } | { ok: false; response: Response }> {
  const raw: unknown = await c.req.json().catch(() => undefined);
  const parsed = schema.safeParse(raw);
  return parsed.success
    ? { ok: true, data: parsed.data }
    : { ok: false, response: contractError(c, "invalidRequest", "body") };
}

/** The `:id` path parameter as a GitHub user ID, or null. */
function parseAccountId(c: Ctx): number | null {
  const raw = c.req.param("id") ?? "";
  if (!/^[1-9][0-9]{0,15}$/.test(raw)) return null;
  const id = Number(raw);
  return Number.isSafeInteger(id) ? id : null;
}

/** The link keys in the Shipped-Link-Keys header, or null. */
function parseLinkKeys(c: Ctx): readonly string[] | null {
  const parsed = linkKeysHeader.safeParse(c.req.header(LINK_KEYS_HEADER) ?? "");
  return parsed.success ? parsed.data : null;
}

function active(user: GitHubUser): Account {
  return { id: user.id, login: user.login, state: "active" };
}

function unixNow(): number {
  return Math.floor(Date.now() / 1000);
}
