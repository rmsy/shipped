/**
 * `GET /health`: which version of the Worker is answering, and the newest
 * migration applied to its database. A deploy checks itself with it
 * (`scripts/smoke.ts`), so it needs no App Check, and it answers nothing
 * else: no counts and no account data.
 */

import { Hono } from "hono";

import type { Env } from "./env";

/** What `/health` answers. */
export interface Health {
  /** The running version's ID, as wrangler prints it when it deploys. */
  readonly version: string;
  /** The newest applied migration's file name, or null when none ever was. */
  readonly migration: string | null;
}

interface HealthEnv {
  Bindings: Env;
}

export const health = new Hono<HealthEnv>();

health.get("/", async (c) => {
  const body: Health = {
    version: c.env.CF_VERSION_METADATA.id,
    migration: await newestMigration(c.env.DB),
  };
  return c.json(body);
});

/**
 * The newest migration in the table wrangler records them in, by file name:
 * they are numbered. Null when the table isn't there, which is a database no
 * migration was ever applied to.
 */
async function newestMigration(db: D1Database): Promise<string | null> {
  const table = await db
    .prepare(
      `SELECT name FROM sqlite_master
       WHERE type = 'table' AND name = 'd1_migrations'`,
    )
    .first();
  if (table === null) return null;
  return db
    .prepare("SELECT name FROM d1_migrations ORDER BY name DESC LIMIT 1")
    .first<string>("name");
}
