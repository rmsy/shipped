/**
 * Unit tests for the App Check middleware. Each `requireAppCheck` case maps
 * to one of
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
  appCheck,
  requireAppCheck,
  requireAppCheckContract,
  type AppCheckEnv,
  type AppCheckFailure,
} from "../src/app-check";
import {
  appCheckJwksHandler,
  getTestAppCheckKeys,
  mockFetch,
  signAppCheckToken,
  type FetchMockHandle,
} from "./helpers";

function makeApp(middleware = requireAppCheck) {
  const app = new Hono<AppCheckEnv>();
  app.use("/secure/*", middleware);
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
  it("returns 401 app_check_required when header is missing", async () => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
    const app = makeApp();
    const res = await app.request("http://w.test/secure/ping", undefined, env);
    expect(res.status).toBe(401);
    expect(await res.json()).toEqual({ error: "app_check_required" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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
    expect(await res.json()).toEqual({ error: "app_check_invalid" });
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

describe("each route group's answer", () => {
  function ping(app: ReturnType<typeof makeApp>, token?: string) {
    return app.request(
      "http://w.test/secure/ping",
      token === undefined
        ? undefined
        : { headers: { [FIREBASE_APPCHECK_HEADER]: token } },
      env,
    );
  }

  beforeEach(() => {
    handle = mockFetch(
      appCheckJwksHandler(() => new Response("nope", { status: 500 })),
    );
  });

  it.each([
    ["missing", () => Promise.resolve(undefined)],
    ["invalid", () => signAppCheckToken({ audience: "projects/999999999" })],
  ] as const)(
    "the contract's routes answer appCheckFailed for a %s token",
    async (message, token) => {
      const res = await ping(makeApp(requireAppCheckContract), await token());
      expect(res.status).toBe(401);
      expect(await res.json()).toEqual({ code: "appCheckFailed", message });
    },
  );

  it("the contract's routes run on with appCheckAppId set", async () => {
    const token = await signAppCheckToken({
      subject: "1:506893557874:ios:abcdef",
    });
    const res = await ping(makeApp(requireAppCheckContract), token);
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({
      ok: true,
      appId: "1:506893557874:ios:abcdef",
    });
  });

  it("hands the failure to the group's answer and stops there", async () => {
    const seen: AppCheckFailure[] = [];
    const app = makeApp(
      appCheck((c, failure) => {
        seen.push(failure);
        return c.text("refused", 418);
      }),
    );

    const missing = await ping(app);
    const invalid = await ping(app, "not.a.jwt");

    expect([missing.status, invalid.status]).toEqual([418, 418]);
    expect(await missing.text()).toBe("refused");
    expect(seen).toEqual(["missing", "invalid"]);
  });
});
