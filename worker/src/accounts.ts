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
export const ERROR_STATUS: Record<ErrorCode, ContentfulStatusCode> = {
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
  const { user, installationIds, emails } = github;

  const now = unixNow();
  const linkKey = newLinkKey();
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
    insertKeyStatement(db, user.id, await hashLinkKey(linkKey), now),
    ...replaceInstallations(db, user.id, installationIds),
    ...(emails === null
      ? []
      : replaceEmails(
          db,
          user.id,
          await emailHashes(c.env.EMAIL_HASH_KEY, emails),
        )),
  ]);

  const response: ConnectResponse = { account: active(user), linkKey };
  // The answer carries a secret: keep it out of every cache.
  c.header("cache-control", "no-store");
  return c.json(response, 200);
});

accounts.post("/:id/refresh", async (c) => {
  const id = parseAccountId(c);
  const keys = parseLinkKeys(c);
  if (id === null || keys === null) {
    return contractError(c, "invalidRequest", "account id or link key");
  }
  const body = await parseBody(c, refreshRequestSchema);
  if (!body.ok) return body.response;

  // The key is checked before GitHub is asked anything, so the route can't
  // be used to test tokens.
  if (!(await accountHasKey(c.env.DB, id, keys))) {
    return contractError(c, "badLinkKey", "unknown link key");
  }

  const github = await askGitHub(body.data.githubToken);
  if (!github.ok) return contractError(c, github.code, github.message);
  const { user, installationIds, emails } = github;
  if (user.id !== id) {
    return contractError(
      c,
      "githubTokenInvalid",
      "token is for another account",
    );
  }

  const db = c.env.DB;
  await db.batch([
    // The ID is the key, so a renamed account keeps its row and its keys.
    db
      .prepare(
        `UPDATE accounts SET login = ?2, state = 'active', updated_at = ?3
          WHERE id = ?1`,
      )
      .bind(id, user.login, unixNow()),
    ...replaceInstallations(db, id, installationIds),
    ...(emails === null
      ? []
      : replaceEmails(db, id, await emailHashes(c.env.EMAIL_HASH_KEY, emails))),
  ]);

  const response: RefreshResponse = { account: active(user) };
  return c.json(response, 200);
});

accounts.delete("/:id", async (c) => {
  const id = parseAccountId(c);
  const keys = parseLinkKeys(c);
  if (id === null || keys === null) {
    return contractError(c, "invalidRequest", "account id or link key");
  }
  if (!(await accountHasKey(c.env.DB, id, keys))) {
    return contractError(c, "badLinkKey", "unknown link key");
  }
  await removeAccount(c.env.DB, id);
  return c.body(null, 204);
});

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

/**
 * Deletes the account and everything that names it, in one transaction:
 * every link key (so copies of an old key stop working at once), its device
 * links, installations, email hashes and log rows.
 */
export async function removeAccount(db: D1Database, id: number): Promise<void> {
  const tables = [
    "commit_log",
    "device_accounts",
    "account_installations",
    "account_emails",
    "link_keys",
  ];
  await db.batch([
    ...tables.map((t) =>
      db.prepare(`DELETE FROM ${t} WHERE account_id = ?1`).bind(id),
    ),
    db.prepare("DELETE FROM accounts WHERE id = ?1").bind(id),
  ]);
}

function replaceInstallations(
  db: D1Database,
  accountId: number,
  installationIds: readonly number[],
): D1PreparedStatement[] {
  return [
    db
      .prepare("DELETE FROM account_installations WHERE account_id = ?1")
      .bind(accountId),
    ...installationIds.map((installationId) =>
      db
        .prepare(
          "INSERT INTO account_installations (account_id, installation_id) VALUES (?1, ?2)",
        )
        .bind(accountId, installationId),
    ),
  ];
}

function replaceEmails(
  db: D1Database,
  accountId: number,
  hashes: readonly string[],
): D1PreparedStatement[] {
  return [
    db
      .prepare("DELETE FROM account_emails WHERE account_id = ?1")
      .bind(accountId),
    ...hashes.map((hash) =>
      db
        .prepare(
          "INSERT INTO account_emails (account_id, email_hash) VALUES (?1, ?2)",
        )
        .bind(accountId, hash),
    ),
  ];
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
 * Who the token belongs to, the Shipped installations it reaches and its
 * verified emails. A token that reaches no installation is refused: an
 * account the App can't read would never count a commit.
 */
async function askGitHub(token: string): Promise<GitHubAnswer> {
  const [user, installations, emails] = await Promise.all([
    fetchUser(token),
    fetchAccessibleInstallationIds(token),
    fetchVerifiedEmails(token),
  ]);
  const failures = [user, installations, emails].flatMap((r) =>
    r.ok ? [] : [r.reason],
  );
  if (failures.includes("unauthorized")) {
    return {
      ok: false,
      code: "githubTokenInvalid",
      message: "GitHub refused the token",
    };
  }
  if (!user.ok || !installations.ok || !emails.ok) {
    return {
      ok: false,
      code: "githubUnreachable",
      message: "GitHub lookup failed",
    };
  }
  if (installations.data.size === 0) {
    return { ok: false, code: "appNotInstalled", message: "no installation" };
  }
  if (emails.data === null) {
    console.warn("accounts: GitHub did not list the account's emails");
  }
  return {
    ok: true,
    user: user.data,
    installationIds: [...installations.data],
    emails: emails.data,
  };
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
