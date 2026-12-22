/**
 * Tells @cloudflare/vitest-pool-workers what shape the `env` import has.
 * Must extend the Worker's `Env` interface so tests can assert on bindings
 * without casting.
 */
import type { Env as WorkerEnv } from "../src/env";
import type { D1Migration } from "@cloudflare/vitest-pool-workers/config";

/** What test/config.test.ts reads of one environment in wrangler.toml. */
export interface WranglerEnvironment {
  name: string;
  vars: Record<string, unknown>;
  d1_databases: {
    binding: string;
    database_name?: string;
    database_id?: string;
    migrations_dir?: string;
  }[];
  ratelimits: {
    name: string;
    namespace_id: string;
    simple: { limit: number; period: number };
  }[];
  version_metadata?: { binding: string } | undefined;
  triggers: { crons?: string[] };
  assets?: { directory?: string } | undefined;
}

declare module "cloudflare:test" {
  interface ProvidedEnv extends WorkerEnv {
    TEST_MIGRATIONS: D1Migration[];
    /** `wrangler.toml`'s production and staging environments, as wrangler
     *  resolves them (vitest.config.ts): JSON of
     *  `Record<"production" | "staging", WranglerEnvironment>`. */
    WRANGLER_ENVIRONMENTS: string;
  }
}
