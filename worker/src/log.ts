/**
 * The 7-day log, read side (#90): `GET /log?since=<asOf>`, with link keys in
 * the Shipped-Link-Keys header.
 *
 * The answer holds the counted commits of the presented accounts from the
 * last 7 days, in the contract's form (`logResponseSchema`), and the accounts
 * whose keys were valid. With `since`, only commits with a row written or
 * changed at or after it: the device passes back the last answer's `asOf`.
 *
 * `asOf` is LOG_OVERLAP_SECONDS before the answer. A writer stamps
 * `written_at` from its own clock, which can be behind the moment its row
 * is committed (a Worker's clock moves only at I/O, and the webhook reads
 * the database before it writes), so a row stamped just before this answer
 * may not be visible to it yet. The overlap makes the next catch-up ask for
 * it again; the rows sent twice are harmless, because the device's merge of
 * a commit is idempotent.
 *
 * The shield's button calls this from an extension with about 6 MB of
 * memory, so the answer stays small: one entry per commit, no messages,
 * nothing but the contract's fields.
 *
 * The write side (#91) is below the route: the webhook writes the rows it
 * counted (`writeCounted`), notes a merged pull request for a squash merge
 * (`notePullRequest`), and a daily job deletes rows older than the window
 * (`pruneLog`).
 */

import { Hono } from "hono";

import { requireAppCheck } from "./app-check";
import {
  LOG_RESPONSE_VERSION,
  logQuerySchema,
  type LogResponse,
} from "./contract";
import {
  accountsForKeys,
  placeholders,
  rateLimited,
  uniqueAccounts,
  withinLimit,
} from "./devices";
import type { Env } from "./env";
import { contractError, parseLinkKeys, unixNow } from "./errors";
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

log.use("*", requireAppCheck);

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

/** One commit counted for one account in one repo: the log's key (#546). */
export interface CommitLogRow {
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
 * A row as a write answers it: `changed` when the write changed what the
 * account's rows of the commit say together. A delivery sends only that
 * (#417).
 */
export interface WrittenRow extends CommitLogRow {
  readonly changed: boolean;
}

/**
 * The accounts' commits from the 7 days before `now`, written at or after
 * `since` when given. A commit is in the window if it arrived or landed in
 * it, so one pushed to a branch earlier and merged within the window is
 * there with its `landedAt`.
 *
 * Each is merged from all of its rows for the accounts, those written before
 * `since` or outside the window too: a commit that lands in a second repo
 * must still say when it was first pushed, or a device that counts both
 * repos could count it on both days.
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
  const accounts = placeholders(accountIds.length, 3);
  const { results } = await db
    .prepare(
      `SELECT ${ROW_COLUMNS}
         FROM commit_sightings
        WHERE account_id IN (${accounts}) AND ${REAL}
          AND commit_id IN (
                SELECT commit_id FROM commit_sightings
                 WHERE account_id IN (${accounts})
                   AND written_at >= ?1
                   AND (received_at >= ?2 OR landed_at >= ?2))
        ORDER BY received_at, commit_id, account_id, repo`,
    )
    .bind(since ?? 0, now - LOG_SECONDS, ...accountIds)
    .all<CommitLogRow>();
  return mergeRows(results);
}

/**
 * One entry per commit from its rows, one per account and repo, given in
 * `received_at` order. The wire
 * format names one repo per commit, so a commit seen in several takes the
 * repo, branch and default branch of one of them, by the rule the app merges
 * two versions of a commit by (`DayLedger.merged` in ios/Shared/Counting):
 * the repo it landed in first or, landed in none, arrived in first. Within a
 * repo they are its earliest arrival's.
 *
 * Like every merge of a commit (contract/README.md, "Commits"), it keeps the
 * earliest of each time, the highest weight, every account, and as co-authors
 * the accounts a row names as one.
 */
export function mergeRows(rows: readonly CommitLogRow[]): LogCommit[] {
  return [...groupBy(rows, (r) => r.commit_id).values()].map(mergeCommit);
}

/** `items` by `key`, in the order each key and item came. */
function groupBy<T>(
  items: readonly T[],
  key: (item: T) => string,
): Map<string, [T, ...T[]]> {
  const groups = new Map<string, [T, ...T[]]>();
  for (const item of items) {
    const group = groups.get(key(item));
    if (group === undefined) groups.set(key(item), [item]);
    else group.push(item);
  }
  return groups;
}

/** One commit's entry from its rows, in `received_at` order. */
function mergeCommit(rows: [CommitLogRow, ...CommitLogRow[]]): LogCommit {
  // The first row to land, or to arrive when none did.
  const first = rows.reduce((a, b) =>
    (b.landed_at ?? Infinity) < (a.landed_at ?? Infinity) ? b : a,
  );
  const home = rows.find((r) => sameRepo(r.repo, first.repo)) ?? first;
  const coAuthored = rows.filter((r) => r.co_author === 1);
  return {
    id: home.commit_id,
    repo: home.repo,
    branch: home.branch,
    defaultBranch: home.default_branch,
    receivedAt: rows[0].received_at,
    ...(first.landed_at !== null ? { landedAt: first.landed_at } : {}),
    weight: Math.max(...rows.map((r) => r.weight)),
    squash: rows.some((r) => r.squash === 1),
    accounts: [...new Set(rows.map((r) => r.account_id))],
    coAuthors: [...new Set(coAuthored.map((r) => r.account_id))],
  };
}

// ---------------------------------------------------------------------------
// Write side (#91)
// ---------------------------------------------------------------------------

/**
 * `received_at` of a pending squash row: a merged pull request whose merge
 * commit no push has brought yet. Such a row holds the pull request's author
 * as `account_id`, its commit count as `weight` and `squash = 1`. Every read
 * leaves it out (`REAL`), so no device sees it, and it never merges with a real arrival: the push that
 * brings the commit alone turns it into a real row, and any other push of
 * the commit deletes it (see `writeCounted`). Unclaimed, it is pruned with
 * the rest after LOG_DAYS.
 */
export const PENDING_SQUASH = 0;

/** SQL: the row is a real arrival. Every read of the log filters by it. */
const REAL = `received_at <> ${PENDING_SQUASH}`;
/** SQL: the row is a pending squash. */
const PENDING = `received_at = ${PENDING_SQUASH}`;

/** One row to write, per counted commit and account. */
export interface LogWrite {
  readonly account: number;
  readonly id: string;
  readonly repo: string;
  readonly branch: string;
  readonly defaultBranch: string;
  readonly receivedAt: number;
  readonly landedAt?: number | undefined;
  readonly weight: number;
  readonly squash: boolean;
  readonly coAuthor: boolean;
}

const ROW_COLUMNS = `account_id, commit_id, repo, branch, default_branch,
              received_at, landed_at, weight, squash, co_author`;

/**
 * Runs `statements` between two reads of the real rows of the commits `ids`
 * (the JSON array `SELECT_ROWS` takes), in one batch. Answers the rows as
 * they are after, each marked `changed` when its account's entry of the
 * commit is no longer what it was before. A row can change and its entry not:
 * a commit that has landed upstream and then reaches a fork gets a row there
 * that says nothing new, and no device should be woken for it (#417).
 */
async function writeThenRead(
  db: D1Database,
  statements: readonly D1PreparedStatement[],
  ids: string,
): Promise<WrittenRow[]> {
  const read = db.prepare(SELECT_ROWS).bind(ids);
  const results = await db.batch<CommitLogRow>([read, ...statements, read]);
  const before = entriesByAccount(results[0]?.results ?? []);
  const rows = results.at(-1)?.results ?? [];
  const after = entriesByAccount(rows);
  return rows.map((r) => {
    const commit = commitOf(r);
    return { ...r, changed: after.get(commit) !== before.get(commit) };
  });
}

/** A row's commit and account. */
const commitOf = (r: CommitLogRow) => `${r.account_id}:${r.commit_id}`;

/** Each account's entry of each commit, as JSON, by `commitOf`. */
function entriesByAccount(rows: readonly CommitLogRow[]): Map<string, string> {
  return new Map(
    [...groupBy(rows, commitOf)].map(([commit, own]) => [
      commit,
      JSON.stringify(mergeCommit(own)),
    ]),
  );
}

/**
 * Writes rows given as one JSON array (`?1`), so a push of any size is one
 * statement. A row that exists is merged as the contract merges a commit:
 * the earliest of each time, the higher weight, squash if either says so,
 * and co-author if either says so. Its branches stay those of its first
 * arrival in the repo. `written_at` is the database's clock, and changes
 * only when something did, so a catch-up isn't sent rows it already has.
 */
const UPSERT_ROWS = `
  INSERT INTO commit_sightings (${ROW_COLUMNS}, written_at)
  SELECT json_extract(value, '$.account'), json_extract(value, '$.id'),
         json_extract(value, '$.repo'), json_extract(value, '$.branch'),
         json_extract(value, '$.defaultBranch'),
         json_extract(value, '$.receivedAt'), json_extract(value, '$.landedAt'),
         json_extract(value, '$.weight'), json_extract(value, '$.squash'),
         json_extract(value, '$.coAuthor'), unixepoch()
    FROM json_each(?1) WHERE true
  ON CONFLICT (account_id, commit_id, repo) DO UPDATE SET
    received_at = min(received_at, excluded.received_at),
    landed_at   = coalesce(min(landed_at, excluded.landed_at),
                           landed_at, excluded.landed_at),
    weight      = max(weight, excluded.weight),
    squash      = max(squash, excluded.squash),
    co_author   = max(co_author, excluded.co_author),
    written_at  = excluded.written_at
  WHERE excluded.received_at < received_at
     OR (excluded.landed_at IS NOT NULL
         AND (landed_at IS NULL OR excluded.landed_at < landed_at))
     OR excluded.weight > weight
     OR excluded.squash > squash
     OR excluded.co_author > co_author`;

/** The real rows of the commits whose IDs are the JSON array `?1`. */
const SELECT_ROWS = `
  SELECT ${ROW_COLUMNS}
    FROM commit_sightings
   WHERE commit_id IN (SELECT value FROM json_each(?1))
     AND ${REAL}
   ORDER BY received_at, commit_id, account_id, repo`;

/**
 * Whether two repo names are the same repo. GitHub's names are ASCII and
 * case-insensitive, so this is SQLite's `COLLATE NOCASE` in TypeScript. In
 * SQL a plain `=` does it: the `repo` column is declared with it.
 */
function sameRepo(a: string, b: string): boolean {
  return a.toLowerCase() === b.toLowerCase();
}

/** The rows as `UPSERT_ROWS` reads them; a missing `landedAt` is NULL. */
function rowsJson(rows: readonly LogWrite[]): string {
  return JSON.stringify(
    rows.map((r) => ({ ...r, squash: +r.squash, coAuthor: +r.coAuthor })),
  );
}

/** The arrival that may complete a squash merge noted by a pull request. */
export interface SquashArrival {
  readonly id: string;
  readonly repo: string;
  readonly branch: string;
  readonly receivedAt: number;
}

/**
 * Writes one push's counted rows and answers every row of those commits as
 * the log now holds them, every account's, unmerged: each device is sent
 * the merge of its own accounts' rows (payload.ts, `commitsForDevice`). A
 * row is marked `changed` when this push wrote it, completed it or raised
 * it; a row it left as it was, such as another account's row of a commit
 * whose ID starts the same, is not.
 *
 * `squash` is the push's only commit when it is new on the default branch.
 * If a merged pull request in the push's repo noted it as pending, the
 * pending row becomes a real one with this arrival's times, and every row of
 * the commit in that repo takes its weight and `squash`. Any other pending
 * row for the push's commits in the push's repo is deleted: the push showed
 * its pull request wasn't a squash. Rows of the commit in another repo, real
 * or pending, are left alone: that repo's own pushes say what happened there,
 * and a commit ID is only 12 characters, so another commit can share it
 * (#416). All of it is one batch, so a pull request noted at the same moment
 * is either seen here or sees this push's rows.
 */
export async function writeCounted(
  db: D1Database,
  rows: readonly LogWrite[],
  squash?: SquashArrival,
): Promise<WrittenRow[]> {
  const ids = [
    ...new Set([...rows.map((r) => r.id), ...(squash ? [squash.id] : [])]),
  ];
  if (ids.length === 0) return [];
  const statements: D1PreparedStatement[] = [];
  if (squash) {
    statements.push(
      db
        .prepare(
          `UPDATE commit_sightings
              SET repo = ?2, branch = ?3, default_branch = ?3,
                  received_at = ?4, landed_at = ?4, written_at = unixepoch()
            WHERE commit_id = ?1 AND repo = ?2 AND ${PENDING}`,
        )
        .bind(squash.id, squash.repo, squash.branch, squash.receivedAt),
    );
  }
  if (rows.length > 0) {
    const json = rowsJson(rows);
    statements.push(
      db
        .prepare(
          `DELETE FROM commit_sightings
            WHERE ${PENDING}
              AND (commit_id, repo) IN (
                    SELECT json_extract(value, '$.id'),
                           json_extract(value, '$.repo')
                      FROM json_each(?1))`,
        )
        .bind(json),
      db.prepare(UPSERT_ROWS).bind(json),
    );
  }
  if (squash) statements.push(spreadSquash(db, squash));
  return writeThenRead(db, statements, JSON.stringify(ids));
}

/**
 * Gives every row of a commit in the squash's repo the weight of its squash
 * row there, and `squash`, where that raises anything.
 */
function spreadSquash(
  db: D1Database,
  squash: SquashArrival,
): D1PreparedStatement {
  return db
    .prepare(
      `UPDATE commit_sightings
          SET weight = max(commit_sightings.weight, s.w), squash = 1,
              written_at = unixepoch()
         FROM (SELECT max(weight) AS w FROM commit_sightings
                WHERE commit_id = ?1 AND repo = ?2
                  AND squash = 1 AND ${REAL}) AS s
        WHERE commit_sightings.commit_id = ?1
          AND commit_sightings.repo = ?2 AND commit_sightings.${REAL}
          AND s.w IS NOT NULL
          AND (commit_sightings.squash = 0 OR commit_sightings.weight < s.w)`,
    )
    .bind(squash.id, squash.repo);
}

/** A merged pull request that may have been squashed. */
export interface MergedPullRequest {
  /** The merge commit's ID. */
  readonly id: string;
  readonly repo: string;
  /** The default branch it was merged into. */
  readonly defaultBranch: string;
  /** Its author's account, a candidate for the repo. */
  readonly author: number;
  /** Its commit count, more than 1. */
  readonly commits: number;
}

/**
 * Credits a merged pull request's squash, in either order of arrival. Only
 * rows of the pull request's repo decide it or are changed (#416).
 *
 * - **Before its push** (the usual order): the pull request is noted as a
 *   pending row, for `writeCounted` to complete. Answers no rows.
 * - **After its push**: if that push brought the merge commit alone, every
 *   row of the commit in the repo takes the pull request's commit count as
 *   its weight, the author gets a row too, and the commit's rows are
 *   answered to send again, those it raised marked `changed`; other repos'
 *   are among them unchanged, as `writeCounted` answers them. Otherwise (a
 *   merge commit or a rebase, or a push that counted for no one) answers
 *   none.
 *
 * "Alone" is read from the log, which keeps no record of a push itself: the
 * commit arrived first on the default branch, and no other commit in the
 * repo has a row from the same arrival. A push's other commits have rows
 * only when they count for someone, so a merge commit or rebase whose other
 * commits count for no linked account reads as alone (see worker/README.md).
 */
export async function notePullRequest(
  db: D1Database,
  pr: MergedPullRequest,
): Promise<WrittenRow[]> {
  const [, found] = await db.batch<CommitLogRow>([
    db
      .prepare(
        `INSERT INTO commit_sightings (${ROW_COLUMNS}, written_at)
         SELECT ?1, ?2, ?3, ?4, ?4, ${PENDING_SQUASH}, NULL, ?5, 1, 0, unixepoch()
          WHERE NOT EXISTS (SELECT 1 FROM commit_sightings
                             WHERE commit_id = ?2 AND repo = ?3 AND ${REAL})
         ON CONFLICT (account_id, commit_id, repo) DO UPDATE SET
           weight = max(weight, excluded.weight)
         WHERE ${PENDING}`,
      )
      .bind(pr.author, pr.id, pr.repo, pr.defaultBranch, pr.commits),
    db.prepare(SELECT_ROWS).bind(JSON.stringify([pr.id])),
  ]);
  const rows = (found?.results ?? []).filter((r) => sameRepo(r.repo, pr.repo));
  const [commit] = mergeRows(rows);
  if (commit === undefined) return [];

  const landed = commit.landedAt;
  if (
    landed === undefined ||
    commit.receivedAt !== landed ||
    commit.branch !== commit.defaultBranch
  ) {
    return [];
  }
  const sameArrival = await db
    .prepare(
      `SELECT 1 FROM commit_sightings
        WHERE commit_id <> ?1 AND repo = ?2
          AND (received_at = ?3 OR landed_at = ?3) AND ${REAL}
        LIMIT 1`,
    )
    .bind(pr.id, commit.repo, landed)
    .first();
  if (sameArrival !== null) return [];

  const raise = (account: number, coAuthor: boolean): LogWrite => ({
    account,
    id: pr.id,
    repo: commit.repo,
    branch: commit.branch,
    defaultBranch: commit.defaultBranch,
    receivedAt: commit.receivedAt,
    landedAt: landed,
    weight: pr.commits,
    squash: true,
    coAuthor,
  });
  const writes = rows.map((r) => raise(r.account_id, r.co_author === 1));
  if (!rows.some((r) => r.account_id === pr.author)) {
    writes.push(raise(pr.author, false));
  }
  return writeThenRead(
    db,
    [db.prepare(UPSERT_ROWS).bind(rowsJson(writes))],
    JSON.stringify([pr.id]),
  );
}

/**
 * Deletes rows outside the window: neither arrived nor landed in the last
 * LOG_DAYS, and unchanged since. A row's times are never later than its
 * `written_at`, so one `written_at` before the cutoff is outside the read
 * window too. A row stays while the account has a newer one of the commit,
 * from another repo, since `readLog` still answers when it was first pushed.
 * Pending squash rows go the same way. Answers how many went.
 */
export async function pruneLog(db: D1Database, now: number): Promise<number> {
  const cutoff = now - LOG_SECONDS;
  // The `+` keeps SQLite to the primary key: by its index on `written_at` it
  // would walk all of the account's recent rows for each old one.
  const result = await db
    .prepare(
      `DELETE FROM commit_sightings
        WHERE received_at < ?1 AND written_at < ?1
          AND NOT EXISTS (
                SELECT 1 FROM commit_sightings AS newer
                 WHERE newer.account_id = commit_sightings.account_id
                   AND newer.commit_id = commit_sightings.commit_id
                   AND +newer.written_at >= ?1)`,
    )
    .bind(cutoff)
    .run();
  return result.meta.changes;
}
