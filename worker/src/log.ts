/**
 * The 7-day log, read side (#90): `GET /log?since=<asOf>`, with link keys in
 * the Shipped-Link-Keys header.
 *
 * The answer holds the counted commits of the presented accounts from the
 * last 7 days, in the contract's form (`logResponseSchema`), and the accounts
 * whose keys were valid. With `since`, only rows written or changed at or
 * after it: the device passes back the last answer's `asOf`.
 *
 * `asOf` is LOG_OVERLAP_SECONDS before the answer. A writer stamps
 * `written_at` from its own clock, which can be behind the moment its row
 * is committed (a Worker's clock moves only at I/O, and the webhook asks
 * GitHub things before it writes), so a row stamped just before this answer
 * may not be visible to it yet. The overlap makes the next catch-up ask for
 * it again; the rows sent twice are harmless, because the device's merge of
 * a commit is idempotent.
 *
 * The shield's button calls this from an extension with about 6 MB of
 * memory, so the answer stays small: one entry per commit, no messages,
 * nothing but the contract's fields. Writing the log and pruning it is #91's.
 */

import { Hono } from "hono";

import { contractError, requireAppCheckContract } from "./accounts";
import {
  LOG_RESPONSE_VERSION,
  logQuerySchema,
  type LogResponse,
} from "./contract";
import {
  accountsForKeys,
  parseLinkKeys,
  placeholders,
  rateLimited,
  uniqueAccounts,
  unixNow,
  withinLimit,
} from "./devices";
import type { Env } from "./env";
import { hashLinkKey } from "./link-keys";

/** How far each `asOf` reaches back, so a row committed late is not missed. */
export const LOG_OVERLAP_SECONDS = 5 * 60;

/** How far back the log reaches. */
export const LOG_DAYS = 7;
const LOG_SECONDS = LOG_DAYS * 24 * 60 * 60;

export type LogCommit = LogResponse["commits"][number];

interface LogEnv {
  Bindings: Env;
}

export const log = new Hono<LogEnv>();

log.use("*", requireAppCheckContract);

log.onError((err, c) => {
  console.error("log: unhandled", err);
  return contractError(c, "internal");
});

log.get("/", async (c) => {
  const query = logQuerySchema.safeParse(c.req.query());
  if (!query.success) return contractError(c, "invalidRequest", "since");
  const keys = parseLinkKeys(c);
  if (keys === null) return contractError(c, "invalidRequest", "link keys");

  const hashes = await Promise.all(keys.map(hashLinkKey));
  // Keyed by the set of keys: the log route has no device ID, and a user's
  // devices share their keys.
  const limitKey = await hashLinkKey([...hashes].sort().join(","));
  if (!(await withinLimit(c.env.LOG_RATE_LIMIT, `log:${limitKey}`))) {
    return rateLimited(c);
  }

  const accounts = uniqueAccounts(await accountsForKeys(c.env.DB, hashes));
  if (accounts.length === 0) {
    return contractError(c, "badLinkKey", "no valid link key");
  }

  const now = unixNow();
  const commits = await readLog(c.env.DB, {
    accountIds: accounts.map((a) => a.id),
    since: query.data.since,
    now,
  });
  const asOf = Math.max(0, now - LOG_OVERLAP_SECONDS);

  const response: LogResponse = {
    v: LOG_RESPONSE_VERSION,
    asOf,
    commits,
    accounts,
  };
  c.header("cache-control", "no-store");
  return c.json(response, 200);
});

interface CommitLogRow {
  readonly account_id: number;
  readonly commit_id: string;
  readonly repo: string;
  readonly branch: string;
  readonly default_branch: string;
  readonly received_at: number;
  readonly landed_at: number | null;
  readonly weight: number;
  readonly squash: number;
  readonly co_author: number;
}

/**
 * The accounts' commits from the 7 days before `now`, written at or after
 * `since` when given. A commit is in the window if it arrived or landed in
 * it, so one pushed to a branch earlier and merged within the window is
 * there with its `landedAt`.
 */
export async function readLog(
  db: D1Database,
  opts: {
    readonly accountIds: readonly number[];
    readonly since?: number | undefined;
    readonly now: number;
  },
): Promise<LogCommit[]> {
  const { accountIds, since, now } = opts;
  if (accountIds.length === 0) return [];
  const { results } = await db
    .prepare(
      `SELECT account_id, commit_id, repo, branch, default_branch,
              received_at, landed_at, weight, squash, co_author
         FROM commit_log
        WHERE account_id IN (${placeholders(accountIds.length, 3)})
          AND written_at >= ?1
          AND (received_at >= ?2 OR landed_at >= ?2)
        ORDER BY received_at, commit_id, account_id`,
    )
    .bind(since ?? 0, now - LOG_SECONDS, ...accountIds)
    .all<CommitLogRow>();
  return mergeRows(results);
}

/**
 * One entry per commit from its rows, one per account (the table's key, so
 * an account appears once). Rows are in `received_at` order, so an entry's
 * repo and branches are those of its earliest arrival. Like every merge of a
 * commit (contract/README.md, "Commits"), it keeps the earliest of each
 * time, the highest weight, every account, and as co-authors the accounts a
 * row names as one.
 */
export function mergeRows(rows: readonly CommitLogRow[]): LogCommit[] {
  type Entry = LogCommit & { accounts: number[]; coAuthors: number[] };
  const byId = new Map<string, Entry>();
  for (const r of rows) {
    const known = byId.get(r.commit_id);
    if (known === undefined) {
      byId.set(r.commit_id, {
        id: r.commit_id,
        repo: r.repo,
        branch: r.branch,
        defaultBranch: r.default_branch,
        receivedAt: r.received_at,
        ...(r.landed_at !== null ? { landedAt: r.landed_at } : {}),
        weight: r.weight,
        squash: r.squash === 1,
        accounts: [r.account_id],
        coAuthors: r.co_author === 1 ? [r.account_id] : [],
      });
      continue;
    }
    known.receivedAt = Math.min(known.receivedAt, r.received_at);
    if (r.landed_at !== null) {
      known.landedAt = Math.min(r.landed_at, known.landedAt ?? r.landed_at);
    }
    known.weight = Math.max(known.weight, r.weight);
    known.squash ||= r.squash === 1;
    known.accounts.push(r.account_id);
    if (r.co_author === 1) known.coAuthors.push(r.account_id);
  }
  return [...byId.values()];
}
