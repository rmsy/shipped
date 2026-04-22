import path from "node:path";
import {
  defineWorkersConfig,
  readD1Migrations,
} from "@cloudflare/vitest-pool-workers/config";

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
            bindings: {
              GITHUB_WEBHOOK_SECRET: "test-webhook-secret",
              GITHUB_CLIENT_ID: "Iv23liTESTCLIENTID",
              GITHUB_CLIENT_SECRET: "test-client-secret",
              APNS_KEY_ID: "TESTKEYID1",
              APNS_TEAM_ID: "TESTTEAMID",
              APNS_AUTH_KEY_P8: "", // set per-test via the test harness
              APNS_BUNDLE_ID: "me.isaacmoore.shipped",
              APNS_HOST: "https://apns.test.invalid",
              FIREBASE_PROJECT_NUMBER: "506893557874",
              TEST_MIGRATIONS: migrations,
            },
          },
        },
      },
    },
  };
});
