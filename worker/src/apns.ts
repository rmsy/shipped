/**
 * APNs: sending a silent push to a device, and what Apple's answer does to
 * the device's row. Token-based auth with the team's .p8 ES256 key.
 *
 * Each device's pushes go to the host of the environment it registered with
 * (#90): `production` for TestFlight and App Store builds, `sandbox` for
 * builds from Xcode. A token is valid on exactly one of them, and the other
 * answers it with `BadDeviceToken`, so that answer alone never removes a
 * device: the push is tried once on the other host first (see
 * `pushToDevice`).
 *
 * We cache the signed JWT for ~50 minutes (APNs accepts up to 60).
 */

import {
  PUSH_PAYLOAD_KEY,
  type PushEnvironment,
  type PushPayload,
} from "./contract";
import { moveDevice, removeDeadDevice } from "./devices";
import type { Env } from "./env";

/** Apple's host for each push environment. */
export const APNS_HOSTS: Readonly<Record<PushEnvironment, string>> = {
  production: "https://api.push.apple.com",
  sandbox: "https://api.sandbox.push.apple.com",
};

export interface ApnsSendInput {
  readonly deviceToken: string;
  readonly environment: PushEnvironment;
  readonly payload: Record<string, unknown>;
  /** Apple keeps only the newest push with the same collapse ID. */
  readonly collapseId?: string;
  readonly env: Env;
}

export interface ApnsSendResult {
  readonly ok: boolean;
  /** Apple's HTTP status, or 0 when the request never got an answer. */
  readonly status: number;
  /** Apple's `reason`, such as `BadDeviceToken`. */
  readonly reason?: string;
  /**
   * With 410: when Apple last confirmed the token was no longer valid, in
   * Unix milliseconds.
   */
  readonly timestamp?: number;
}

// Cache lives at module scope — Workers isolates share this across requests
// within the same isolate, which is the intended behavior. There is no TTL
// leak risk since the cached blob is just a signed JWT with a short lifetime.
//
// The entry goes in as soon as a mint starts, so every caller that arrives
// before it finishes shares that one mint: a burst of pushes on a cold
// isolate signs one JWT (Apple answers `TooManyProviderTokenUpdates` when
// the token changes too often). A mint that fails takes its entry out.
// workerd signs synchronously (`importKey` and `sign` return settled
// promises), so a mint is pending only within the request that started it.
interface CachedJwt {
  readonly token: Promise<string>;
  readonly expiresAtMs: number;
  readonly keyId: string;
  readonly teamId: string;
  /** The token, once the mint has finished. */
  signed?: string;
}

let cachedJwt: CachedJwt | null = null;

/** Exposed for tests — resets the in-memory JWT cache. */
export function _resetApnsJwtCache(): void {
  cachedJwt = null;
}

const FIFTY_MINUTES_MS = 50 * 60 * 1000;

/** Base64url without padding. Works on raw bytes. */
function b64url(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) {
    bin += String.fromCharCode(b);
  }
  return btoa(bin).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function b64urlString(str: string): string {
  return b64url(new TextEncoder().encode(str));
}

/**
 * Parse a PEM-encoded EC private key (PKCS#8) into raw DER bytes, stripping
 * the BEGIN/END lines and any whitespace/newlines. Handles both `\n` and
 * escaped `\\n` (secrets managers sometimes mangle multiline values).
 */
export function pemToPkcs8Bytes(pem: string): Uint8Array {
  const normalized = pem.replace(/\\n/g, "\n");
  const lines = normalized
    .split("\n")
    .map((l) => l.trim())
    .filter(
      (l) =>
        l.length > 0 &&
        !l.startsWith("-----BEGIN") &&
        !l.startsWith("-----END"),
    );
  const b64 = lines.join("");
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i += 1) {
    out[i] = bin.charCodeAt(i);
  }
  return out;
}

async function importP8Key(pem: string): Promise<CryptoKey> {
  const pkcs8 = pemToPkcs8Bytes(pem);
  return crypto.subtle.importKey(
    "pkcs8",
    pkcs8,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
}

/**
 * Mint a fresh ES256 JWT for APNs. Header `{alg:"ES256", kid}`; claims
 * `{iss, iat}`. Signature bytes are the raw (r||s) form Web Crypto returns
 * for ECDSA, which is exactly what APNs expects (JOSE ES256 — not DER).
 */
async function mintApnsJwt(env: Env, nowMs: number): Promise<string> {
  const headerJson = JSON.stringify({
    alg: "ES256",
    kid: env.APNS_KEY_ID,
    typ: "JWT",
  });
  const claimsJson = JSON.stringify({
    iss: env.APNS_TEAM_ID,
    iat: Math.floor(nowMs / 1000),
  });

  const signingInput = `${b64urlString(headerJson)}.${b64urlString(claimsJson)}`;
  const key = await importP8Key(env.APNS_AUTH_KEY_P8);
  const sig = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(signingInput),
  );
  return `${signingInput}.${b64url(new Uint8Array(sig))}`;
}

/**
 * Return a valid JWT, minting + caching on cold start or after TTL / when
 * the key-id or team-id has changed (e.g., across environments in tests).
 * Callers that arrive while a mint is in progress share it; a mint that
 * fails is not kept, so the next call tries again.
 */
export function getApnsJwt(env: Env): Promise<string> {
  const nowMs = Date.now();
  if (
    cachedJwt &&
    cachedJwt.expiresAtMs > nowMs &&
    cachedJwt.keyId === env.APNS_KEY_ID &&
    cachedJwt.teamId === env.APNS_TEAM_ID
  ) {
    // Once signed, each caller gets a promise of its own: a request never
    // waits on one that another request made.
    const { signed, token } = cachedJwt;
    return signed === undefined ? token : Promise.resolve(signed);
  }
  const entry: CachedJwt = {
    token: mintApnsJwt(env, nowMs),
    expiresAtMs: nowMs + FIFTY_MINUTES_MS,
    keyId: env.APNS_KEY_ID,
    teamId: env.APNS_TEAM_ID,
  };
  cachedJwt = entry;
  entry.token.then(
    (token) => {
      entry.signed = token;
    },
    () => {
      if (cachedJwt === entry) cachedJwt = null;
    },
  );
  return entry.token;
}

/**
 * Forgets the cached JWT if it is still `token`, the one Apple refused. A
 * push that was sent with an older token leaves a newer or pending one
 * alone, so a burst of refusals mints once.
 */
function dropApnsJwt(token: string): void {
  if (cachedJwt?.signed === token) cachedJwt = null;
}

/** Apple's error body (`{"reason": "...", "timestamp": ...}`), never throwing. */
function parseApnsError(body: string): { reason?: string; timestamp?: number } {
  try {
    const parsed: unknown = JSON.parse(body);
    if (typeof parsed !== "object" || parsed === null) return {};
    const { reason, timestamp } = parsed as Record<string, unknown>;
    return {
      ...(typeof reason === "string" ? { reason } : {}),
      ...(typeof timestamp === "number" ? { timestamp } : {}),
    };
  } catch {
    return {};
  }
}

/** Reasons that mean our JWT was refused, so a fresh one is minted next. */
const PROVIDER_TOKEN_REASONS = new Set([
  "ExpiredProviderToken",
  "InvalidProviderToken",
]);

/**
 * Sends one silent push to one host, the environment's. Changes nothing in
 * the database: `pushToDevice` decides what the answer means for the device.
 * A request that gets no answer is reported as status 0.
 */
export async function sendSilentPush(
  input: ApnsSendInput,
): Promise<ApnsSendResult> {
  const { deviceToken, environment, payload, collapseId, env } = input;
  const jwt = await getApnsJwt(env);
  const url = `${APNS_HOSTS[environment]}/3/device/${deviceToken}`;

  let res: Response;
  try {
    res = await fetch(url, {
      method: "POST",
      headers: {
        authorization: `bearer ${jwt}`,
        "apns-push-type": "background",
        "apns-priority": "5",
        "apns-topic": env.APNS_BUNDLE_ID,
        ...(collapseId !== undefined ? { "apns-collapse-id": collapseId } : {}),
        "content-type": "application/json",
      },
      body: JSON.stringify(payload),
    });
  } catch (err) {
    console.warn("apns: no answer", err);
    return { ok: false, status: 0 };
  }

  if (res.ok) return { ok: true, status: res.status };

  const error = parseApnsError(await res.text());
  if (error.reason !== undefined && PROVIDER_TOKEN_REASONS.has(error.reason)) {
    dropApnsJwt(jwt);
  }
  return { ok: false, status: res.status, ...error };
}

/** The full notification for a silent push: `aps` and the contract's payload. */
export function buildSilentPushPayload(
  payload: PushPayload,
): Record<string, unknown> {
  return {
    aps: { "content-available": 1 },
    [PUSH_PAYLOAD_KEY]: payload,
  };
}

// ---------------------------------------------------------------------------
// What an answer does to the device
// ---------------------------------------------------------------------------

/** The device a push is for, as its row holds it. */
export interface PushTarget {
  readonly deviceId: string;
  readonly pushToken: string;
  readonly environment: PushEnvironment;
}

export type PushOutcome =
  /** Apple took the push, on `environment`'s host. */
  | { readonly kind: "sent"; readonly environment: PushEnvironment }
  /** The token is dead: the device and its links were removed. */
  | { readonly kind: "removed"; readonly reason: string }
  /** Not delivered; the device is kept. */
  | {
      readonly kind: "failed";
      readonly status: number;
      readonly reason?: string;
    };

const OTHER: Readonly<Record<PushEnvironment, PushEnvironment>> = {
  production: "sandbox",
  sandbox: "production",
};

function isBadToken(r: ApnsSendResult): boolean {
  return r.status === 400 && r.reason === "BadDeviceToken";
}

/** Apple's "this token is no longer valid": 410, whatever the reason. */
function isUnregistered(r: ApnsSendResult): boolean {
  return r.status === 410;
}

/**
 * Sends a silent push to a device and applies Apple's answer to its row:
 *
 * - Taken: nothing changes.
 * - 410 (`Unregistered`, `ExpiredToken`): the token is dead, so the device
 *   and its links are removed, unless it registered again after the time
 *   Apple gave.
 * - `BadDeviceToken`: the token may belong to the other environment, so the
 *   push is tried once on the other host. If that host takes it, the device
 *   registered with the wrong environment: it is kept, and moved to the one
 *   that worked. If that host says the token is bad or dead too, the device
 *   is removed. Any other answer keeps it.
 * - Anything else (Apple or our credentials failing, `DeviceTokenNotForTopic`,
 *   which means our bundle ID is wrong, not the device's token): kept.
 *
 * Each change applies only while the row still holds the token that was
 * pushed to, so a device that registered a new token meanwhile is untouched.
 */
export async function pushToDevice(
  env: Env,
  target: PushTarget,
  payload: Record<string, unknown>,
  collapseId?: string,
): Promise<PushOutcome> {
  const send = (environment: PushEnvironment) =>
    sendSilentPush({
      deviceToken: target.pushToken,
      environment,
      payload,
      env,
      ...(collapseId !== undefined ? { collapseId } : {}),
    });

  const first = await send(target.environment);
  if (first.ok) return { kind: "sent", environment: target.environment };

  if (isUnregistered(first)) {
    await removeDevice(env.DB, target, first.timestamp);
    return { kind: "removed", reason: first.reason ?? "Unregistered" };
  }

  if (!isBadToken(first)) return failed(first);

  const other = OTHER[target.environment];
  const second = await send(other);
  if (second.ok) {
    console.warn(
      `apns: device registered as ${target.environment} but is ${other}`,
    );
    await moveDevice(env.DB, target.deviceId, target.pushToken, other);
    return { kind: "sent", environment: other };
  }
  if (isBadToken(second) || isUnregistered(second)) {
    await removeDevice(env.DB, target, second.timestamp);
    return { kind: "removed", reason: second.reason ?? "BadDeviceToken" };
  }
  return failed(first);
}

function failed(r: ApnsSendResult): PushOutcome {
  return {
    kind: "failed",
    status: r.status,
    ...(r.reason !== undefined ? { reason: r.reason } : {}),
  };
}

/**
 * Removes the device and its links while its row still holds the token, and,
 * given Apple's time (Unix ms), only if it hasn't registered since: Apple
 * says a token registered after that time is good.
 */
function removeDevice(
  db: D1Database,
  target: PushTarget,
  invalidSinceMs: number | undefined,
): Promise<void> {
  return removeDeadDevice(
    db,
    target.deviceId,
    target.pushToken,
    invalidSinceMs === undefined
      ? Number.MAX_SAFE_INTEGER
      : Math.floor(invalidSinceMs / 1000),
  );
}
