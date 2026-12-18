import { describe, expect, it } from "vitest";
import { env } from "cloudflare:test";
import appEnvironments from "../../ios/Shared/Backend/Environment.swift?raw";
import type { WranglerEnvironment } from "./env";

// wrangler.toml's two environments, as wrangler resolves them: the top level
// is production, `[env.staging]` is staging (#137). An environment doesn't
// inherit vars, D1 databases or rate limits, so a binding added to one and
// forgotten in the other only shows up here, or in a broken deploy.

const { production, staging } = JSON.parse(env.WRANGLER_ENVIRONMENTS) as Record<
  "production" | "staging",
  WranglerEnvironment
>;
const environments = [
  ["production", production],
  ["staging", staging],
] as const;

/** The `[vars]` the Worker reads (src/env.ts). Secrets aren't in the file. */
const REQUIRED_VARS = [
  "APNS_KEY_ID",
  "APNS_TEAM_ID",
  "APNS_BUNDLE_ID",
  "GITHUB_CLIENT_ID",
  "FIREBASE_PROJECT_NUMBER",
];
const RATE_LIMITS = ["REGISTER_RATE_LIMIT", "LOG_RATE_LIMIT"];

const database = (e: WranglerEnvironment) =>
  e.d1_databases.find((d) => d.binding === "DB");

describe.each(environments)("wrangler.toml, %s", (_, config) => {
  it("sets every var the Worker reads", () => {
    for (const name of REQUIRED_VARS) {
      expect(config.vars[name], name).toEqual(expect.any(String));
      expect(config.vars[name], name).not.toBe("");
    }
  });

  it("binds its D1 database as DB, with the migrations", () => {
    const db = database(config);
    expect(db?.database_name).toBeTruthy();
    expect(db?.database_id).toBeTruthy();
    expect(db?.migrations_dir).toBe("migrations");
  });

  it("has both rate limits, at production's limits", () => {
    for (const name of RATE_LIMITS) {
      const limit = config.ratelimits.find((r) => r.name === name);
      const productionLimit = production.ratelimits.find(
        (r) => r.name === name,
      );
      expect(limit, name).toBeDefined();
      expect(limit?.simple, name).toEqual(productionLimit?.simple);
    }
  });

  it("runs the daily job and serves the site", () => {
    expect(config.triggers.crons?.length).toBeGreaterThan(0);
    expect(config.assets?.directory).toBe("./public");
  });
});

describe("staging", () => {
  it("is a Worker of its own, with its own database", () => {
    expect(production.name).toBe("shipped");
    expect(staging.name).toBe("shipped-staging");
    expect(database(staging)?.database_name).not.toBe(
      database(production)?.database_name,
    );
    expect(database(staging)?.database_id).not.toBe(
      database(production)?.database_id,
    );
  });

  it("has its own GitHub App", () => {
    expect(staging.vars.GITHUB_CLIENT_ID).not.toBe(
      production.vars.GITHUB_CLIENT_ID,
    );
  });

  it("counts its rate limits apart from production's", () => {
    const namespaces = [...production.ratelimits, ...staging.ratelimits].map(
      (r) => r.namespace_id,
    );
    expect(new Set(namespaces).size).toBe(namespaces.length);
  });

  it("shares the Apple push key and the Firebase project", () => {
    for (const name of [
      "APNS_KEY_ID",
      "APNS_TEAM_ID",
      "APNS_BUNDLE_ID",
      "FIREBASE_PROJECT_NUMBER",
    ]) {
      expect(staging.vars[name], name).toBe(production.vars[name]);
    }
  });
});

describe("the app's environments (ios/Shared/Backend/Environment.swift)", () => {
  it.each(environments)("names %s's Worker and GitHub App", (_, config) => {
    expect(appEnvironments).toContain(`"${config.name}.rmsy.workers.dev"`);
    expect(appEnvironments).toContain(
      `"${String(config.vars.GITHUB_CLIENT_ID)}"`,
    );
  });
});

describe("the test pool", () => {
  it("binds every var production has", () => {
    const bindings = env as unknown as Record<string, unknown>;
    for (const name of Object.keys(production.vars)) {
      expect(bindings[name], name).toBeTruthy();
    }
  });
});
