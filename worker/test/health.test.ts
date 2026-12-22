import { beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../src/index";
import { resetDb, seedAccount } from "./helpers";

const version = env.CF_VERSION_METADATA.id;
const newest = env.TEST_MIGRATIONS.at(-1)?.name;

const getHealth = () => app.request("/health", {}, env);

beforeEach(resetDb);

describe("GET /health", () => {
  it("answers the version and the newest migration, without App Check", async () => {
    const res = await getHealth();
    expect(res.status).toBe(200);
    expect(newest).toMatch(/^\d{4}_.+\.sql$/);
    expect(await res.json()).toEqual({ version, migration: newest });
  });

  it("answers nothing else, whatever the database holds", async () => {
    await seedAccount(1);
    expect(await (await getHealth()).json()).toEqual({
      version,
      migration: newest,
    });
  });

  // Each test's changes to the database are undone after it.
  it.each([
    ["there is no migrations table", "DROP TABLE d1_migrations"],
    ["the migrations table is empty", "DELETE FROM d1_migrations"],
  ])("says no migration was applied when %s", async (_, sql) => {
    await env.DB.prepare(sql).run();
    const res = await getHealth();
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ version, migration: null });
  });
});
