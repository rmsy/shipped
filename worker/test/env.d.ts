/**
 * Tells @cloudflare/vitest-pool-workers what shape the `env` import has.
 * Must extend the Worker's `Env` interface so tests can assert on bindings
 * without casting.
 */
import type { Env as WorkerEnv } from "../src/env";
import type { D1Migration } from "@cloudflare/vitest-pool-workers/config";

declare module "cloudflare:test" {
  interface ProvidedEnv extends WorkerEnv {
    TEST_MIGRATIONS: D1Migration[];
  }
}
