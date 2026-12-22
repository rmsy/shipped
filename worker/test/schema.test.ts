import { applyD1Migrations, env } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";

import { PENDING_SQUASH } from "../src/log";
import { resetDb, seedAccount } from "./helpers";

/**
 * The steps SQLite plans on `commit_sightings` for `sql`, as `EXPLAIN QUERY PLAN`
 * words them. There is always at least one.
 */
async function logSteps(sql: string, params: unknown[]): Promise<string[]> {
  const { results } = await env.DB.prepare(`EXPLAIN QUERY PLAN ${sql}`)
    .bind(...params)
    .all<{ detail: string }>();
  const steps = results
    .map((r) => r.detail)
    .filter((s) => /\bcommit_sightings\b/.test(s));
  expect(steps.length).toBeGreaterThan(0);
  return steps;
}

const ID = "abcdef123456";
const IDS = JSON.stringify([ID, "123456abcdef"]);

describe("commit_sightings' commit ID index (#309, #546)", () => {
  it("is on commit_id alone", async () => {
    const { results } = await env.DB.prepare(
      "SELECT name FROM pragma_index_info('idx_commit_sightings_commit')",
    ).all<{ name: string }>();
    expect(results.map((r) => r.name)).toEqual(["commit_id"]);
  });

  // The webhook's lookups by commit ID in src/log.ts, as they are written
  // there. Each finds a commit's rows for every account, so the primary key,
  // which leads with account_id, can't serve them.
  it.each([
    [
      "the rows a push or pull request answers (SELECT_ROWS)",
      `SELECT * FROM commit_sightings
        WHERE commit_id IN (SELECT value FROM json_each(?1))
          AND received_at <> 0
        ORDER BY received_at, commit_id, account_id, repo`,
      [IDS],
    ],
    [
      "the squash weight spread to every row (spreadSquash)",
      `UPDATE commit_sightings
          SET weight = max(commit_sightings.weight, s.w), squash = 1,
              written_at = unixepoch()
         FROM (SELECT max(weight) AS w FROM commit_sightings
                WHERE commit_id = ?1 AND repo = ?2
                  AND squash = 1 AND received_at <> 0) AS s
        WHERE commit_sightings.commit_id = ?1 AND commit_sightings.repo = ?2
          AND commit_sightings.received_at <> 0
          AND s.w IS NOT NULL
          AND (commit_sightings.squash = 0 OR commit_sightings.weight < s.w)`,
      [ID, "o/r"],
    ],
    [
      "the check for a real row before noting a pull request (notePullRequest)",
      `SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM commit_sightings
                                   WHERE commit_id = ?1 AND repo = ?2
                                     AND received_at <> 0)`,
      [ID, "o/r"],
    ],
  ])("serves %s", async (_name, sql, params) => {
    for (const step of await logSteps(sql, params)) {
      expect(step).toContain(
        "USING INDEX idx_commit_sightings_commit (commit_id=?)",
      );
    }
  });

  // writeCounted's lookups of pending squashes also name received_at = 0,
  // which idx_commit_sightings_received serves too. SQLite may take either index:
  // both find only the commit's rows or the few pending ones.
  it.each([
    [
      "a pending squash completed by its push",
      `UPDATE commit_sightings
          SET repo = ?2, branch = ?3, default_branch = ?3,
              received_at = ?4, landed_at = ?4, written_at = unixepoch()
        WHERE commit_id = ?1 AND repo = ?2 AND received_at = 0`,
      [ID, "o/r", "main", 1],
    ],
    [
      "the delete of pending squashes",
      `DELETE FROM commit_sightings
        WHERE received_at = 0
          AND (commit_id, repo) IN (
                SELECT json_extract(value, '$.id'), json_extract(value, '$.repo')
                  FROM json_each(?1))`,
      [JSON.stringify([{ id: ID, repo: "o/r" }])],
    ],
    [
      "the prune's look for a newer row of the commit",
      `SELECT 1 FROM commit_sightings
        WHERE account_id = ?1 AND commit_id = ?2 AND +written_at >= ?3`,
      [1, ID, 1],
    ],
  ])("leaves no full scan in %s", async (_name, sql, params) => {
    for (const step of await logSteps(sql, params))
      expect(step).toMatch(/^SEARCH commit_sightings USING /);
  });
});

/**
 * Between the migration and the deploy, and after a rollback, the Worker of
 * before #546 writes `commit_log`. Its statements, as they were in
 * src/log.ts.
 */
describe("the log's move to commit_sightings (#546)", () => {
  const ALICE = 5550001;
  const REPO = "alice/app";

  beforeEach(async () => {
    await resetDb();
    await seedAccount(ALICE);
  });

  interface OldRow {
    receivedAt: number;
    landedAt?: number;
    weight?: number;
    squash?: number;
    repo?: string;
    id?: string;
  }

  /** The old push and pending-row write, which merges into any repo's row. */
  const oldWrite = (r: OldRow) =>
    env.DB.prepare(
      `INSERT INTO commit_log (account_id, commit_id, repo, branch,
         default_branch, received_at, landed_at, weight, squash, co_author,
         written_at)
       VALUES (${ALICE}, ?1, ?2, 'main', 'main', ?3, ?4, ?5, ?6, 0, unixepoch())
       ON CONFLICT (account_id, commit_id) DO UPDATE SET
         received_at = min(received_at, excluded.received_at),
         landed_at   = coalesce(min(landed_at, excluded.landed_at),
                                landed_at, excluded.landed_at),
         weight      = max(weight, excluded.weight),
         squash      = max(squash, excluded.squash),
         written_at  = excluded.written_at`,
    )
      .bind(
        r.id ?? ID,
        r.repo ?? REPO,
        r.receivedAt,
        r.landedAt ?? null,
        r.weight ?? 1,
        r.squash ?? 0,
      )
      .run();

  const oldPending = (weight: number) =>
    oldWrite({ receivedAt: PENDING_SQUASH, weight, squash: 1 });

  async function moved() {
    const { results } = await env.DB.prepare(
      `SELECT repo, received_at, landed_at, weight, squash
         FROM commit_sightings ORDER BY commit_id, repo`,
    ).all();
    return results.map((r) => Object.values(r));
  }

  it("copies the rows the log already has", async () => {
    await env.DB.batch(
      [
        "DROP TRIGGER commit_log_arrival",
        "DROP TRIGGER commit_log_completed",
        "DROP TRIGGER commit_log_raised",
        "DROP TRIGGER commit_log_dropped",
        "DROP TABLE commit_sightings",
        "DELETE FROM d1_migrations WHERE name LIKE '0005_%'",
      ].map((sql) => env.DB.prepare(sql)),
    );
    await oldWrite({ receivedAt: 100, landedAt: 200 });
    await oldWrite({
      id: "123456abcdef",
      receivedAt: PENDING_SQUASH,
      weight: 4,
      squash: 1,
    });

    await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);

    expect(await moved()).toEqual([
      [REPO, PENDING_SQUASH, null, 4, 1],
      [REPO, 100, 200, 1, 0],
    ]);
    // And its triggers are back.
    await oldWrite({ id: "bbbbbbbbbbbb", receivedAt: 300 });
    expect(await moved()).toHaveLength(3);
  });

  it("carries over what the old Worker writes, each repo's arrival in its own row", async () => {
    await oldWrite({ receivedAt: 100 });
    expect(await moved()).toEqual([[REPO, 100, null, 1, 0]]);
    await oldWrite({ receivedAt: 200, landedAt: 200 });
    expect(await moved()).toEqual([[REPO, 100, 200, 1, 0]]);
    // The old table merges this into the row above.
    await oldWrite({ repo: "org/app", receivedAt: 300, landedAt: 300 });
    expect(await moved()).toEqual([
      [REPO, 100, 200, 1, 0],
      ["org/app", 300, 300, 1, 0],
    ]);
  });

  it("carries over a squash's weight spread to a row already there", async () => {
    await oldWrite({ receivedAt: 200, landedAt: 200 });
    await env.DB.prepare(
      `UPDATE commit_log SET weight = 4, squash = 1, written_at = unixepoch()`,
    ).run();
    expect(await moved()).toEqual([[REPO, 200, 200, 4, 1]]);
  });

  it("carries over a pending squash, completed or dropped", async () => {
    await oldPending(4);
    expect(await moved()).toEqual([[REPO, PENDING_SQUASH, null, 4, 1]]);
    await env.DB.prepare(
      `UPDATE commit_log
          SET repo = ?2, branch = 'main', default_branch = 'main',
              received_at = 200, landed_at = 200, written_at = unixepoch()
        WHERE commit_id = ?1 AND received_at = 0`,
    )
      .bind(ID, REPO)
      .run();
    expect(await moved()).toEqual([[REPO, 200, 200, 4, 1]]);

    await resetDb();
    await seedAccount(ALICE);
    await oldPending(4);
    await env.DB.prepare(`DELETE FROM commit_log WHERE received_at = 0`).run();
    expect(await moved()).toEqual([]);
  });

  it("after a rollback, never makes a newer row worse", async () => {
    await env.DB.prepare(
      `INSERT INTO commit_sightings (account_id, commit_id, repo, branch,
         default_branch, received_at, landed_at, weight, squash, written_at)
       VALUES (${ALICE}, ?1, ?2, 'main', 'main', 100, 200, 4, 1, 900)`,
    )
      .bind(ID, REPO)
      .run();
    await oldPending(9);
    expect(await moved()).toEqual([[REPO, 100, 200, 4, 1]]);
    await env.DB.prepare(`DELETE FROM commit_log`).run();
    await oldWrite({ receivedAt: 300, landedAt: 300 });
    expect(await moved()).toEqual([[REPO, 100, 200, 4, 1]]);
  });

  it("after a rollback, gives a push no weight from a pull request only the new table has", async () => {
    await env.DB.prepare(
      `INSERT INTO commit_sightings (account_id, commit_id, repo, branch,
         default_branch, received_at, weight, squash, written_at)
       VALUES (${ALICE}, ?1, ?2, 'main', 'main', 0, 5, 1, 900)`,
    )
      .bind(ID, REPO)
      .run();
    await oldWrite({ receivedAt: 200, landedAt: 200 });
    expect(await moved()).toEqual([[REPO, 200, 200, 1, 0]]);
  });

  it("leaves the new rows alone when the old Worker prunes, and takes the old ones along", async () => {
    await oldWrite({ receivedAt: 100 });
    await env.DB.prepare(`DELETE FROM commit_log`).run();
    expect(await moved()).toEqual([[REPO, 100, null, 1, 0]]);

    await oldWrite({ receivedAt: 200 });
    await env.DB.prepare(`DELETE FROM commit_sightings`).run();
    const old = await env.DB.prepare(`SELECT * FROM commit_log`).all();
    expect(old.results).toEqual([]);
  });
});
