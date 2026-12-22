import path from "node:path";
import {
  defineWorkersConfig,
  readD1Migrations,
} from "@cloudflare/vitest-pool-workers/config";
import { unstable_readConfig } from "wrangler";
import type { WranglerEnvironment } from "./test/env";

/** What `test/config.test.ts` checks of one environment in `wrangler.toml`,
 *  as wrangler resolves it. The tests run in workerd, which can't read it. */
function wranglerEnvironment(env?: string): WranglerEnvironment {
  const config = unstable_readConfig(
    { config: path.join(__dirname, "wrangler.toml"), env },
    { hideWarnings: true },
  ) as WranglerEnvironment;
  const {
    name,
    vars,
    d1_databases,
    ratelimits,
    version_metadata,
    triggers,
    assets,
  } = config;
  return {
    name,
    vars,
    d1_databases,
    ratelimits,
    version_metadata,
    triggers,
    assets,
  };
}

export default defineWorkersConfig(async () => {
  const migrations = await readD1Migrations(path.join(__dirname, "migrations"));

  return {
    test: {
      setupFiles: ["./test/apply-migrations.ts"],
      coverage: {
        include: ["src/**/*.ts"],
        reporter: ["text", "html"],
      },
      poolOptions: {
        workers: {
          singleWorker: true,
          miniflare: {
            compatibilityDate: "2024-12-30",
            compatibilityFlags: ["nodejs_compat"],
            d1Databases: ["DB"],
            // As in wrangler.toml, but for connect: tests' connects all come
            // from one address, and the real limit would stop
            // test/security/conditions.test.ts. Tests that check a limit swap
            // in fakes (envWithFakeLimiters in test/helpers.ts).
            ratelimits: {
              REGISTER_RATE_LIMIT: { simple: { limit: 10, period: 60 } },
              LOG_RATE_LIMIT: { simple: { limit: 30, period: 60 } },
              CONNECT_RATE_LIMIT: { simple: { limit: 10_000, period: 60 } },
            },
            bindings: {
              GITHUB_WEBHOOK_SECRET: "test-webhook-secret",
              GITHUB_CLIENT_ID: "Iv23liTESTCLIENTID",
              GITHUB_CLIENT_SECRET: "test-client-secret",
              APNS_KEY_ID: "TESTKEYID1",
              APNS_TEAM_ID: "TESTTEAMID",
              APNS_AUTH_KEY_P8: "", // set per-test via the test harness
              APNS_BUNDLE_ID: "me.isaacmoore.shipped",
              FIREBASE_PROJECT_NUMBER: "506893557874",
              // A plain value: this Miniflare has no version metadata binding.
              CF_VERSION_METADATA: {
                id: "0b1c2d3e-4f50-6172-8394-a5b6c7d8e9f0",
                tag: "",
                timestamp: "",
              },
              TEST_MIGRATIONS: migrations,
              WRANGLER_ENVIRONMENTS: JSON.stringify({
                production: wranglerEnvironment(),
                staging: wranglerEnvironment("staging"),
              }),
            },
          },
        },
      },
    },
  };
});
