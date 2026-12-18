import { env } from "cloudflare:test";
import { describe, expect, it } from "vitest";

/**
 * The steps SQLite plans on `commit_log` for `sql`, as `EXPLAIN QUERY PLAN`
 * words them. There is always at least one.
 */
async function logSteps(sql: string, params: unknown[]): Promise<string[]> {
  const { results } = await env.DB.prepare(`EXPLAIN QUERY PLAN ${sql}`)
    .bind(...params)
    .all<{ detail: string }>();
  const steps = results
    .map((r) => r.detail)
    .filter((s) => /\bcommit_log\b/.test(s));
  expect(steps.length).toBeGreaterThan(0);
  return steps;
}

const ID = "abcdef123456";
const IDS = JSON.stringify([ID, "123456abcdef"]);

describe("commit_log's commit ID index (#309)", () => {
  it("is on commit_id alone", async () => {
    const { results } = await env.DB.prepare(
      "SELECT name FROM pragma_index_info('idx_commit_log_commit')",
    ).all<{ name: string }>();
    expect(results.map((r) => r.name)).toEqual(["commit_id"]);
  });

  // The webhook's lookups by commit ID in src/log.ts, as they are written
  // there. Each finds a commit's rows for every account, so the primary key,
  // which leads with account_id, can't serve them.
  it.each([
    [
      "the rows a push or pull request answers (SELECT_ROWS)",
      `SELECT * FROM commit_log
        WHERE commit_id IN (SELECT value FROM json_each(?1))
          AND received_at <> 0
        ORDER BY received_at, commit_id, account_id`,
      [IDS],
    ],
    [
      "the squash weight spread to every row (spreadSquash)",
      `UPDATE commit_log
          SET weight = max(commit_log.weight, s.w), squash = 1,
              written_at = unixepoch()
         FROM (SELECT max(weight) AS w FROM commit_log
                WHERE commit_id = ?1 AND squash = 1 AND received_at <> 0) AS s
        WHERE commit_log.commit_id = ?1 AND commit_log.received_at <> 0
          AND s.w IS NOT NULL
          AND (commit_log.squash = 0 OR commit_log.weight < s.w)`,
      [ID],
    ],
    [
      "the check for a real row before noting a pull request (notePullRequest)",
      `SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM commit_log
                                   WHERE commit_id = ?1 AND received_at <> 0)`,
      [ID],
    ],
  ])("serves %s", async (_name, sql, params) => {
    for (const step of await logSteps(sql, params)) {
      expect(step).toContain("USING INDEX idx_commit_log_commit (commit_id=?)");
    }
  });

  // writeCounted's lookups of pending squashes also name received_at = 0,
  // which idx_commit_log_received serves too. SQLite may take either index:
  // both find only the commit's rows or the few pending ones.
  it.each([
    [
      "a pending squash completed by its push",
      `UPDATE commit_log
          SET repo = ?2, branch = ?3, default_branch = ?3,
              received_at = ?4, landed_at = ?4, written_at = unixepoch()
        WHERE commit_id = ?1 AND received_at = 0`,
      [ID, "o/r", "main", 1],
    ],
    [
      "the delete of pending squashes",
      `DELETE FROM commit_log
        WHERE received_at = 0
          AND commit_id IN (SELECT value FROM json_each(?1))`,
      [IDS],
    ],
  ])("leaves no full scan in %s", async (_name, sql, params) => {
    for (const step of await logSteps(sql, params))
      expect(step).toMatch(/^SEARCH commit_log USING /);
  });
});
