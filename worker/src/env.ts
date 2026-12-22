/**
 * Bindings and secrets for the Shipped Worker. Keep this in sync with
 * `wrangler.toml` and the `wrangler secret put` list in `README.md`.
 */
export interface Env {
  /** D1 binding from wrangler.toml. */
  readonly DB: D1Database;

  /** The running version, which `GET /health` names (wrangler.toml). */
  readonly CF_VERSION_METADATA: WorkerVersionMetadata;

  /** Shared secret used to verify the `X-Hub-Signature-256` header. */
  readonly GITHUB_WEBHOOK_SECRET: string;

  /** GitHub App OAuth client id (public; committed as a var). */
  readonly GITHUB_CLIENT_ID: string;

  /** GitHub App OAuth client secret — server-side only. The iOS app never
   *  sees this. The Worker appends it to the /oauth/{exchange,refresh} body
   *  before forwarding to GitHub, and signs the token check of
   *  /accounts/connect and /accounts/:id/refresh with it. */
  readonly GITHUB_CLIENT_SECRET: string;

  /** HMAC key for the stored hashes of linked accounts' email addresses
   *  (security condition 1). At least 32 characters; never in the database.
   *  Changing it orphans every stored hash until each account refreshes. */
  readonly EMAIL_HASH_KEY: string;

  /** APNs auth-key identifier (10-char kid) from App Store Connect. */
  readonly APNS_KEY_ID: string;

  /** Apple Developer team id (10-char). Used as JWT `iss` claim. */
  readonly APNS_TEAM_ID: string;

  /** Raw .p8 PEM, newlines preserved (multi-line secret). */
  readonly APNS_AUTH_KEY_P8: string;

  /** APNs topic / app bundle id, e.g. `me.isaacmoore.shipped`. */
  readonly APNS_BUNDLE_ID: string;

  /** Limits `POST /device/register` per device ID (wrangler.toml). */
  readonly REGISTER_RATE_LIMIT: RateLimit;

  /** Limits `GET /log` per set of link keys (wrangler.toml). */
  readonly LOG_RATE_LIMIT: RateLimit;

  /** Limits `POST /accounts/connect` per network (wrangler.toml). */
  readonly CONNECT_RATE_LIMIT: RateLimit;

  /** Firebase project number (not project id). Used as `iss`/`aud` claim
   *  values when verifying App Check JWTs. Public identifier; safe to commit. */
  readonly FIREBASE_PROJECT_NUMBER: string;
}
