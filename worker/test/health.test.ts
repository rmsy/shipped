import { beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../src/index";
import type { Env } from "../src/env";
import wranglerToml from "../wrangler.toml?raw";
import { resetDb, seedAccount } from "./helpers";

const VERSION = "0b1c2d3e-4f50-6172-8394-a5b6c7d8e9f0";
const workerEnv: Env = {
  ...env,
  CF_VERSION_METADATA: { id: VERSION, tag: "", timestamp: "" },
};

const newest = env.TEST_MIGRATIONS.at(-1)?.name;

const getHealth = () => app.request("/health", {}, workerEnv);

beforeEach(resetDb);

describe("GET /health", () => {
  it("answers the version and the newest migration, without App Check", async () => {
    const res = await getHealth();
    expect(res.status).toBe(200);
    expect(newest).toMatch(/^\d{4}_.+\.sql$/);
    expect(await res.json()).toEqual({ version: VERSION, migration: newest });
  });

  it("answers nothing else, whatever the database holds", async () => {
    await seedAccount(1);
    expect(await (await getHealth()).json()).toEqual({
      version: VERSION,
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
    expect(await res.json()).toEqual({ version: VERSION, migration: null });
  });
});

// An environment doesn't inherit the binding, and without it /health is a 500.
describe("wrangler.toml", () => {
  it.each([
    ["production", "[version_metadata]"],
    ["staging", "[env.staging.version_metadata]"],
  ])("binds the version metadata in %s", (_, table) => {
    expect(wranglerToml).toContain(
      `\n${table}\nbinding = "CF_VERSION_METADATA"\n`,
    );
  });
});
