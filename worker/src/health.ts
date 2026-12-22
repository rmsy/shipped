/**
 * `GET /health`: which version of the Worker is answering, the newest
 * migration applied to its database, and the minimum app version it tells
 * apps. A deploy checks itself with it (`scripts/smoke.ts`), so it needs no
 * App Check, and it answers nothing else: no counts and no account data.
 */

import { Hono } from "hono";

import { storedMinimum } from "./app-version";
import type { Env } from "./env";

/** What `/health` answers. */
export interface Health {
  /** The running version's ID, as wrangler prints it when it deploys. */
  readonly version: string;
  /** The newest applied migration's file name, or null when none ever was. */
  readonly migration: string | null;
  /** The minimum supported app version, or null while there is none. */
  readonly minimumAppVersion: string | null;
}

interface HealthEnv {
  Bindings: Env;
}

export const health = new Hono<HealthEnv>();

health.get("/", async (c) => {
  const [migration, minimumAppVersion] = await Promise.all([
    newestMigration(c.env.DB),
    minimum(c.env.DB),
  ]);
  const body: Health = {
    version: c.env.CF_VERSION_METADATA.id,
    migration,
    minimumAppVersion,
  };
  return c.json(body);
});

/** The minimum app version. Null too before its migration is applied, so that
 *  `/health` can still say which migration is missing. */
async function minimum(db: D1Database): Promise<string | null> {
  return (await tableExists(db, "minimum_app_version"))
    ? storedMinimum(db)
    : null;
}

/**
 * The newest migration in the table wrangler records them in, by file name:
 * they are numbered. Null when the table isn't there, which is a database no
 * migration was ever applied to.
 */
async function newestMigration(db: D1Database): Promise<string | null> {
  if (!(await tableExists(db, "d1_migrations"))) return null;
  return db
    .prepare("SELECT name FROM d1_migrations ORDER BY name DESC LIMIT 1")
    .first<string>("name");
}

async function tableExists(db: D1Database, name: string): Promise<boolean> {
  const table = await db
    .prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?1")
    .bind(name)
    .first();
  return table !== null;
}
