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
    expect(await res.json()).toEqual({
      version,
      migration: newest,
      minimumAppVersion: null,
    });
  });

  it("answers nothing else, whatever the database holds", async () => {
    await seedAccount(1);
    expect(await (await getHealth()).json()).toEqual({
      version,
      migration: newest,
      minimumAppVersion: null,
    });
  });

  it("names the minimum app version once there is one", async () => {
    await env.DB.prepare(
      "INSERT INTO minimum_app_version VALUES (1, '1.0', 0)",
    ).run();
    expect(await (await getHealth()).json()).toMatchObject({
      minimumAppVersion: "1.0",
    });
  });

  // So that the smoke script names the missing migration, not a 500.
  it("still answers when the minimum's table isn't there yet", async () => {
    await env.DB.prepare("DROP TABLE minimum_app_version").run();
    const res = await getHealth();
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ minimumAppVersion: null });
  });

  // Each test's changes to the database are undone after it.
  it.each([
    ["there is no migrations table", "DROP TABLE d1_migrations"],
    ["the migrations table is empty", "DELETE FROM d1_migrations"],
  ])("says no migration was applied when %s", async (_, sql) => {
    await env.DB.prepare(sql).run();
    const res = await getHealth();
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ version, migration: null });
  });
});
