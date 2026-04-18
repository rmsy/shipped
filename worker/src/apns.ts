/**
 * APNs silent-push module. Token-based auth using the team's .p8 ES256 key.
 *
 * We cache the signed JWT for ~50 minutes (APNs accepts up to 60). The
 * payload/headers for silent pushes are documented in the plan — the caller
 * passes the pre-built `payload`; we add transport headers and POST.
 */

import type { Env } from "./env";

export interface ApnsSendInput {
  readonly deviceToken: string;
  readonly payload: Record<string, unknown>;
  readonly collapseId: string;
  readonly env: Env;
}

export interface ApnsSendResult {
  readonly ok: boolean;
  readonly status: number;
  readonly reason?: string;
  readonly permanent: boolean;
}

// Cache lives at module scope — Workers isolates share this across requests
// within the same isolate, which is the intended behavior. There is no TTL
// leak risk since the cached blob is just a signed JWT with a short lifetime.
interface CachedJwt {
  readonly token: string;
  readonly expiresAtMs: number;
  readonly keyId: string;
  readonly teamId: string;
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
async function mintApnsJwt(env: Env, nowMs: number): Promise<CachedJwt> {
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
  const token = `${signingInput}.${b64url(new Uint8Array(sig))}`;

  return {
    token,
    expiresAtMs: nowMs + FIFTY_MINUTES_MS,
    keyId: env.APNS_KEY_ID,
    teamId: env.APNS_TEAM_ID,
  };
}

/**
 * Return a valid JWT, minting + caching on cold start or after TTL / when
 * the key-id or team-id has changed (e.g., across environments in tests).
 */
export async function getApnsJwt(env: Env): Promise<string> {
  const nowMs = Date.now();
  if (
    cachedJwt &&
    cachedJwt.expiresAtMs > nowMs &&
    cachedJwt.keyId === env.APNS_KEY_ID &&
    cachedJwt.teamId === env.APNS_TEAM_ID
  ) {
    return cachedJwt.token;
  }
  cachedJwt = await mintApnsJwt(env, nowMs);
  return cachedJwt.token;
}

/** Parse APNs error body ({"reason":"..."}) without throwing. */
function parseApnsReason(body: string): string | undefined {
  try {
    const parsed: unknown = JSON.parse(body);
    if (
      typeof parsed === "object" &&
      parsed !== null &&
      "reason" in parsed &&
      typeof (parsed as { reason: unknown }).reason === "string"
    ) {
      return (parsed as { reason: string }).reason;
    }
  } catch {
    /* non-JSON body — leave reason undefined */
  }
  return undefined;
}

const PERMANENT_REASONS = new Set([
  "Unregistered",
  "BadDeviceToken",
  "DeviceTokenNotForTopic",
]);

/**
 * Send one silent push to one device. Caller constructs the complete
 * payload object (so push / pr / issue shapes live with the event packer,
 * not here). Returns `permanent: true` when the device token is dead and
 * the caller should delete the row.
 */
export async function sendSilentPush(
  input: ApnsSendInput,
): Promise<ApnsSendResult> {
  const { deviceToken, payload, collapseId, env } = input;
  const host = env.APNS_HOST ?? "https://api.push.apple.com";
  const jwt = await getApnsJwt(env);
  const url = `${host}/3/device/${deviceToken}`;

  const res = await fetch(url, {
    method: "POST",
    headers: {
      authorization: `bearer ${jwt}`,
      "apns-push-type": "background",
      "apns-priority": "5",
      "apns-topic": env.APNS_BUNDLE_ID,
      "apns-collapse-id": collapseId,
      "content-type": "application/json",
    },
    body: JSON.stringify(payload),
  });

  if (res.ok) {
    return { ok: true, status: res.status, permanent: false };
  }

  const bodyText = await res.text();
  const reason = parseApnsReason(bodyText);
  const permanent =
    res.status === 410 ||
    (reason !== undefined && PERMANENT_REASONS.has(reason));
  return {
    ok: false,
    status: res.status,
    ...(reason !== undefined ? { reason } : {}),
    permanent,
  };
}

/** Build the full APS payload for a silent push. */
export function buildSilentPushPayload(
  descriptor: Record<string, unknown>,
): Record<string, unknown> {
  return {
    aps: { "content-available": 1 },
    ev: descriptor,
  };
}
