/**
 * Test helpers: schema seeding, fake APNs p8 key generation, fetch mocking.
 *
 * We generate a throw-away EC P-256 key in-process and export it as PEM so
 * the APNs JWT signer has real key material without any test fixtures
 * needing to live on disk.
 */

import { env } from "cloudflare:test";

let cachedPem: string | null = null;

// The schema is applied once per test run via `setupFiles` in vitest.config.ts
// (which calls `applyD1Migrations(env.DB, env.TEST_MIGRATIONS)`). We only need
// to truncate between tests.
export async function resetDb(): Promise<void> {
  await env.DB.prepare("DELETE FROM devices").run();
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
