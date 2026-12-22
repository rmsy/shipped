/**
 * Test helpers: schema seeding, fake APNs p8 key generation, fetch mocking,
 * an in-process App Check JWT signer so tests can drive the new
 * `requireAppCheck` middleware without a live Firebase dependency, and what
 * the route tests share (fake rate limiters, a seeded account, the contract's
 * error answer).
 *
 * We generate a throw-away EC P-256 key in-process and export it as PEM so
 * the APNs JWT signer has real key material without any test fixtures
 * needing to live on disk.
 */

import { env } from "cloudflare:test";
import { SignJWT, exportJWK, generateKeyPair, type JWK } from "jose";
import { expect } from "vitest";

import { FIREBASE_APPCHECK_HEADER, FIREBASE_JWKS_URL } from "../src/app-check";
import {
  errorBodySchema,
  type ErrorBody,
  type ErrorCode,
} from "../src/contract";
import type { Env } from "../src/env";
import { hashLinkKey, insertKeyStatement, newLinkKey } from "../src/link-keys";

let cachedPem: string | null = null;

// The schema is applied once per test run via `setupFiles` in vitest.config.ts
// (which calls `applyD1Migrations(env.DB, env.TEST_MIGRATIONS)`). We only need
// to truncate between tests.
export async function resetDb(): Promise<void> {
  const tables = [
    "commit_sightings",
    "commit_log",
    "device_accounts",
    "devices",
    "account_installations",
    "account_emails",
    "link_keys",
    "accounts",
  ];
  await env.DB.batch(tables.map((t) => env.DB.prepare(`DELETE FROM ${t}`)));
}

function bytesToB64(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

/** Build a throwaway PKCS#8 PEM for an ES256 key. Cached per process. */
export async function makeTestP8(): Promise<string> {
  if (cachedPem) return cachedPem;
  const pair = (await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  )) as CryptoKeyPair;
  const pkcs8 = (await crypto.subtle.exportKey(
    "pkcs8",
    pair.privateKey,
  )) as ArrayBuffer;
  const b64 = bytesToB64(new Uint8Array(pkcs8));
  const chunks = b64.match(/.{1,64}/g) ?? [b64];
  cachedPem = `-----BEGIN PRIVATE KEY-----\n${chunks.join("\n")}\n-----END PRIVATE KEY-----\n`;
  return cachedPem;
}

export function installP8IntoEnv(pem: string): void {
  (env as unknown as { APNS_AUTH_KEY_P8: string }).APNS_AUTH_KEY_P8 = pem;
}

/** Set a fetch mock for the duration of one test. Returns a recording array. */
export interface FetchCall {
  readonly url: string;
  readonly method: string;
  readonly headers: Record<string, string>;
  readonly body: string | null;
}

export interface FetchMockHandle {
  readonly calls: readonly FetchCall[];
  restore(): void;
}

export function mockFetch(
  handler: (req: Request) => Promise<Response> | Response,
): FetchMockHandle {
  const original = globalThis.fetch;
  const calls: FetchCall[] = [];
  const mock = async (
    input: RequestInfo | URL,
    init?: RequestInit,
  ): Promise<Response> => {
    const req = new Request(input as RequestInfo, init);
    let body: string | null = null;
    if (init?.body != null) {
      if (typeof init.body === "string") {
        body = init.body;
      } else {
        body = await req.clone().text();
      }
    }
    const headers: Record<string, string> = {};
    req.headers.forEach((v, k) => {
      headers[k] = v;
    });
    calls.push({ url: req.url, method: req.method, headers, body });
    return handler(req);
  };
  globalThis.fetch = mock as typeof fetch;
  return {
    calls,
    restore: () => {
      globalThis.fetch = original;
    },
  };
}

// --- App Check test helpers --------------------------------------------------

/**
 * Process-level test keypair for signing fake App Check JWTs. Lazily created
 * once so tests can share the same public JWK (matching `kid`) across cases.
 */
let cachedAppCheckKeys: {
  privateKey: CryptoKey;
  publicJwk: JWK & { kid: string; alg: string; use: string };
} | null = null;

const APP_CHECK_TEST_KID = "test-key-1";

export async function getTestAppCheckKeys(): Promise<{
  privateKey: CryptoKey;
  publicJwk: JWK & { kid: string; alg: string; use: string };
}> {
  if (cachedAppCheckKeys) return cachedAppCheckKeys;
  const { privateKey, publicKey } = await generateKeyPair("RS256", {
    extractable: true,
  });
  const jwk = await exportJWK(publicKey);
  cachedAppCheckKeys = {
    privateKey: privateKey as unknown as CryptoKey,
    publicJwk: { ...jwk, kid: APP_CHECK_TEST_KID, alg: "RS256", use: "sig" },
  };
  return cachedAppCheckKeys;
}

export interface SignAppCheckTokenOptions {
  readonly issuer?: string;
  readonly audience?: string | readonly string[];
  readonly subject?: string;
  readonly expirationTime?: string | number;
  readonly alg?: string;
  readonly typ?: string;
  readonly kid?: string;
  /** Override the signing key (e.g. a second keypair to simulate tampering). */
  readonly signingKey?: CryptoKey;
}

/**
 * Mint a signed App Check JWT using the shared test keypair. Every option has
 * a sane Firebase-shaped default — individual fields can be overridden to
 * exercise specific verification-failure paths.
 */
export async function signAppCheckToken(
  opts: SignAppCheckTokenOptions = {},
): Promise<string> {
  const { privateKey } = await getTestAppCheckKeys();
  const projectNumber = (env as unknown as { FIREBASE_PROJECT_NUMBER: string })
    .FIREBASE_PROJECT_NUMBER;
  const jwt = new SignJWT({})
    .setProtectedHeader({
      alg: opts.alg ?? "RS256",
      typ: opts.typ ?? "JWT",
      kid: opts.kid ?? APP_CHECK_TEST_KID,
    })
    .setIssuer(
      opts.issuer ?? `https://firebaseappcheck.googleapis.com/${projectNumber}`,
    )
    .setAudience(
      (opts.audience ?? `projects/${projectNumber}`) as string | string[],
    )
    .setIssuedAt();

  if (opts.subject !== undefined) {
    jwt.setSubject(opts.subject);
  } else {
    jwt.setSubject("1:506893557874:ios:test");
  }
  jwt.setExpirationTime(opts.expirationTime ?? "1h");

  return jwt.sign(
    (opts.signingKey ?? privateKey) as unknown as Parameters<
      typeof jwt.sign
    >[0],
  );
}

/**
 * JWKS-mock builder to drop into `mockFetch()`. Returns the test public JWK
 * when Firebase's JWKS endpoint is hit; forwards other requests to the passed
 * inner handler.
 */
export function appCheckJwksHandler(
  inner: (req: Request) => Promise<Response> | Response,
): (req: Request) => Promise<Response> {
  return async (req) => {
    if (req.url === FIREBASE_JWKS_URL) {
      const { publicJwk } = await getTestAppCheckKeys();
      return new Response(JSON.stringify({ keys: [publicJwk] }), {
        status: 200,
        headers: { "content-type": "application/json" },
      });
    }
    return inner(req);
  };
}

/**
 * Attach a valid App Check header to a `RequestInit`-shaped object for use
 * with `app.request()`. Pass in any existing headers — we merge.
 */
export async function withValidAppCheck(
  init: RequestInit = {},
): Promise<RequestInit> {
  const token = await signAppCheckToken();
  const merged = new Headers(init.headers);
  merged.set(FIREBASE_APPCHECK_HEADER, token);
  return { ...init, headers: merged };
}

export async function signWebhook(
  rawBody: string,
  secret: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const mac = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(rawBody),
  );
  const bytes = new Uint8Array(mac);
  let hex = "";
  for (const b of bytes) {
    hex += b.toString(16).padStart(2, "0");
  }
  return `sha256=${hex}`;
}

// --- Route test helpers ------------------------------------------------------

/** A rate limiter that records each key it's asked about. */
export interface FakeLimiter extends RateLimit {
  readonly keys: string[];
  /** Whether it lets requests through; true until a test says otherwise. */
  allow: boolean;
}

function fakeLimiter(): FakeLimiter {
  const keys: string[] = [];
  const limiter: FakeLimiter = {
    keys,
    allow: true,
    limit: ({ key }) => {
      keys.push(key);
      return Promise.resolve({ success: limiter.allow });
    },
  };
  return limiter;
}

/**
 * The test env with a fresh fake limiter in each rate limiting binding, so a
 * test can refuse requests or see the keys asked about. Make one per test:
 * the real bindings vitest.config.ts gives keep their counts between tests.
 */
export function envWithFakeLimiters(): {
  env: Env;
  register: FakeLimiter;
  log: FakeLimiter;
  connect: FakeLimiter;
} {
  const register = fakeLimiter();
  const log = fakeLimiter();
  const connect = fakeLimiter();
  return {
    env: {
      ...env,
      REGISTER_RATE_LIMIT: register,
      LOG_RATE_LIMIT: log,
      CONNECT_RATE_LIMIT: connect,
    },
    register,
    log,
    connect,
  };
}

/**
 * An account with one link key, which is returned, and the given App
 * installations. A `needsReconnect` account with none reads as
 * `appNotInstalled`.
 */
export async function seedAccount(
  id: number,
  state: "active" | "needsReconnect" = "active",
  installations: readonly number[] = [],
): Promise<string> {
  const key = newLinkKey();
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO accounts (id, login, state, created_at, updated_at)
       VALUES (?1, ?2, ?3, 1, 1)`,
    ).bind(id, `user${id}`, state),
    insertKeyStatement(env.DB, id, await hashLinkKey(key), 1),
    ...installations.map((i) =>
      env.DB.prepare(
        `INSERT INTO account_installations (account_id, installation_id)
         VALUES (?1, ?2)`,
      ).bind(id, i),
    ),
  ]);
  return key;
}

/** Checks `res` is the contract's error with this status and code. */
export async function expectError(
  res: Response,
  status: number,
  code: ErrorCode,
): Promise<ErrorBody> {
  expect(res.status).toBe(status);
  const body = errorBodySchema.parse(await res.json());
  expect(body.code).toBe(code);
  return body;
}
