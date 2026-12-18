/**
 * Unit tests for the `requireAppCheck` middleware. Each case maps to one of
 * Firebase's 8 documented verification steps (or the helper requirements
 * around them). We mount the middleware on a throwaway route so we can
 * exercise the 401 / passthrough behaviour without pulling in the full
 * app (which needs D1, APNs stubs, etc.).
 */

import { Hono } from "hono";
import { SignJWT, generateKeyPair } from "jose";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import {
  FIREBASE_APPCHECK_HEADER,
  _resetJwksCacheForTests,
  requireAppCheck,
  type AppCheckEnv,
} from "../src/app-check";
import {
  appCheckJwksHandler,
  getTestAppCheckKeys,
  mockFetch,
  signAppCheckToken,
  type FetchMockHandle,
} from "./helpers";

function makeApp() {
  const app = new Hono<AppCheckEnv>();
  app.use("/secure/*", requireAppCheck);
  app.get("/secure/ping", (c) =>
    c.json({ ok: true, appId: c.var.appCheckAppId }),
  );
  return app;
}

let handle: FetchMockHandle | null = null;

beforeEach(() => {
  _resetJwksCacheForTests();
});

afterEach(() => {
  handle?.restore();
  handle = null;
});

describe("requireAppCheck", () => {
  it("returns 401 appCheckFailed (missing) when header is missing", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const app = makeApp();
    const res = await app.request("http://w.test/secure/ping", undefined, env);
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "missing",
    });
  });

  it("returns 401 for a malformed JWT", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: "not.a.jwt" } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("returns 401 when alg is not RS256", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    // Mint an HS256 token — jose will refuse because algorithms pins RS256.
    const hs = await new SignJWT({ sub: "1:506893557874:ios:test" })
      .setProtectedHeader({ alg: "HS256", typ: "JWT" })
      .setIssuer(
        `https://firebaseappcheck.googleapis.com/${env.FIREBASE_PROJECT_NUMBER}`,
      )
      .setAudience(`projects/${env.FIREBASE_PROJECT_NUMBER}`)
      .setExpirationTime("1h")
      .setIssuedAt()
      .sign(new TextEncoder().encode("secret"));

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: hs } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("returns 401 when typ is not JWT", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const token = await signAppCheckToken({ typ: "AppCheckJWT" });

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("returns 401 when the signature is tampered", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    // Sign with a DIFFERENT keypair than the one exposed via the JWKS mock.
    const { privateKey: wrongKey } = await generateKeyPair("RS256", {
      extractable: true,
    });
    const { publicJwk } = await getTestAppCheckKeys();
    const tampered = await signAppCheckToken({
      signingKey: wrongKey as unknown as CryptoKey,
      kid: publicJwk.kid,
    });

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: tampered } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("returns 401 when exp is in the past", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const token = await signAppCheckToken({
      expirationTime: Math.floor(Date.now() / 1000) - 60,
    });

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("returns 401 when iss is the wrong project number", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const token = await signAppCheckToken({
      issuer: "https://firebaseappcheck.googleapis.com/999999999",
    });

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("returns 401 when aud is wrong", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const token = await signAppCheckToken({ audience: "projects/999999999" });

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("returns 401 when sub is empty", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const token = await signAppCheckToken({ subject: "" });

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
      env,
    );
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({
      code: "appCheckFailed",
      message: "invalid",
    });
  });

  it("happy path — valid token lets the handler run and exposes sub as appCheckAppId", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const token = await signAppCheckToken({
      subject: "1:506893557874:ios:abcdef",
    });

    const app = makeApp();
    const res = await app.request(
      "http://w.test/secure/ping",
      { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
      env,
    );
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({
      ok: true,
      appId: "1:506893557874:ios:abcdef",
    });
  });

  it("fetches the JWKS origin only once across N consecutive requests", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const app = makeApp();
    for (let i = 0; i < 5; i++) {
      const token = await signAppCheckToken();
      const res = await app.request(
        "http://w.test/secure/ping",
        { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
        env,
      );
      expect(res.status).toBe(200);
    }

    const jwksCalls = handle.calls.filter(
      (c) =>
        new URL(c.url).origin === "https://firebaseappcheck.googleapis.com" &&
        new URL(c.url).pathname === "/v1/jwks",
    );
    expect(jwksCalls).toHaveLength(1);
  });
});
