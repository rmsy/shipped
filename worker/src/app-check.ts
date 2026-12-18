/**
 * Firebase App Check JWT verification (Hono middleware).
 *
 * Enforces Firebase's 8 documented verification steps from
 * https://firebase.google.com/docs/app-check/custom-resource-backend
 * on every device-originated request (`/accounts`, `/device`, `/log`,
 * `/oauth`). There is one middleware, `appCheck`; each route group chooses
 * how a failure is answered. The GitHub webhook remains HMAC-signed and is
 * NOT covered by this middleware.
 *
 * Steps 2 (signature), 3 (`alg=RS256`), 5 (`iss`), 6 (`exp`), 7 (`aud`) are
 * enforced via `jose.jwtVerify` options. Step 4 (`typ=JWT`) and step 8
 * (non-empty `sub`) are checked explicitly below. Step 1 (fetching the JWKS)
 * is handled by `jose.createRemoteJWKSet`, which also handles key rotation
 * (re-fetch on unknown `kid`) and in-isolate caching.
 */

import { createRemoteJWKSet, jwtVerify, errors as joseErrors } from "jose";
import type { Context, MiddlewareHandler } from "hono";

import type { Env } from "./env";
import { contractError } from "./errors";

export const FIREBASE_JWKS_URL =
  "https://firebaseappcheck.googleapis.com/v1/jwks";
export const FIREBASE_APPCHECK_HEADER = "X-Firebase-AppCheck";

const JWKS_URL = new URL(FIREBASE_JWKS_URL);

// One JWKS fetcher per isolate, shared across requests. Firebase's guidance is
// to cache JWKS for up to 6h; `jose` re-fetches on unknown `kid` subject to
// `cooldownDuration`, so key rotation doesn't cause a 401 blip.
let getJwks = createRemoteJWKSet(JWKS_URL, {
  cacheMaxAge: 6 * 60 * 60 * 1000,
  cooldownDuration: 30 * 1000,
});

/**
 * Test-only: drop the module-level JWKS cache so tests can swap fetch mocks
 * between cases without isolate-cached JWKs bleeding across tests.
 */
export function _resetJwksCacheForTests(): void {
  getJwks = createRemoteJWKSet(JWKS_URL, {
    cacheMaxAge: 6 * 60 * 60 * 1000,
    cooldownDuration: 30 * 1000,
  });
}

export type AppCheckResult =
  | { ok: true; appId: string }
  | { ok: false; reason: string };

export async function verifyAppCheckJwt(
  token: string,
  env: Env,
): Promise<AppCheckResult> {
  try {
    const { payload, protectedHeader } = await jwtVerify(token, getJwks, {
      algorithms: ["RS256"],
      issuer: `https://firebaseappcheck.googleapis.com/${env.FIREBASE_PROJECT_NUMBER}`,
      audience: `projects/${env.FIREBASE_PROJECT_NUMBER}`,
    });

    if (protectedHeader.typ !== "JWT") {
      return { ok: false, reason: "bad_typ" };
    }

    if (typeof payload.sub !== "string" || payload.sub.length === 0) {
      return { ok: false, reason: "missing_sub" };
    }

    return { ok: true, appId: payload.sub };
  } catch (err) {
    if (err instanceof joseErrors.JWTExpired) {
      return { ok: false, reason: "expired" };
    }
    if (err instanceof joseErrors.JWTClaimValidationFailed) {
      return { ok: false, reason: `claim:${err.claim}` };
    }
    if (err instanceof joseErrors.JWSSignatureVerificationFailed) {
      return { ok: false, reason: "bad_sig" };
    }
    if (err instanceof joseErrors.JOSEError) {
      return { ok: false, reason: err.code ?? "jose_error" };
    }
    return { ok: false, reason: "unknown" };
  }
}

/** Why a request failed App Check, for the route group's answer. */
export type AppCheckFailure = "missing" | "invalid";

/** What the middleware needs from, and gives to, the app it runs in. */
export interface AppCheckEnv {
  Bindings: Env;
  Variables: { appCheckAppId: string };
}

/**
 * The App Check middleware. A request without a valid token gets the route
 * group's `answer`; one with a valid token runs on, with the token's app ID
 * (its `sub`) as `appCheckAppId`.
 */
export function appCheck(
  answer: (c: Context, failure: AppCheckFailure) => Response,
): MiddlewareHandler<AppCheckEnv> {
  return async (c, next) => {
    const token = c.req.header(FIREBASE_APPCHECK_HEADER);
    if (!token) return answer(c, "missing");

    const result = await verifyAppCheckJwt(token, c.env);
    if (!result.ok) {
      // Reasons surface only in logs (wrangler tail) — clients always see the
      // same opaque error to avoid leaking signal to scripted abusers.
      console.warn(`app_check_invalid: ${result.reason}`);
      return answer(c, "invalid");
    }

    c.set("appCheckAppId", result.appId);
    await next();
  };
}

/**
 * App Check for the routes that speak the contract (`/accounts`, `/device`,
 * `/log`): a failure is the contract's `appCheckFailed`.
 */
export const requireAppCheckContract = appCheck((c, failure) =>
  contractError(c, "appCheckFailed", failure),
);

/**
 * App Check for the OAuth routes, which still answer in the 0.1 shape:
 * `{ "error": "app_check_required" }` without a token,
 * `{ "error": "app_check_invalid" }` with a bad one.
 */
export const requireAppCheck = appCheck((c, failure) =>
  c.json(
    {
      error: failure === "missing" ? "app_check_required" : "app_check_invalid",
    },
    401,
  ),
);
