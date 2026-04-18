/**
 * GitHub OAuth token-exchange proxy.
 *
 * The iOS app does the PKCE authorize leg on-device and receives a `code` via
 * the custom-scheme redirect. It then POSTs `{code, code_verifier, redirect_uri}`
 * here; we add `client_id` + `client_secret` (required by GitHub even with
 * PKCE) and form-urlencode to GitHub's token endpoint. Success and error
 * bodies are proxied back verbatim so the device surfaces the real GitHub
 * error description instead of an opaque 5xx.
 *
 * Routes:
 *   POST /oauth/exchange  — initial code → token
 *   POST /oauth/refresh   — refresh_token → new token pair
 */

import type { Context } from "hono";
import { z } from "zod";

import type { Env } from "./env";

const tokenEndpoint = "https://github.com/login/oauth/access_token";

const exchangeBodySchema = z.object({
  code: z.string().min(1).max(512),
  code_verifier: z.string().min(43).max(128),
  redirect_uri: z
    .string()
    .url()
    .or(z.string().regex(/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//)),
});

const refreshBodySchema = z.object({
  refresh_token: z.string().min(1).max(1024),
});

type HonoCtx = Context<{ Bindings: Env }>;

/** POST /oauth/exchange */
export async function handleExchange(c: HonoCtx): Promise<Response> {
  const parsed = await parseJsonBody(c, exchangeBodySchema);
  if (parsed.kind === "error") return parsed.response;

  return forwardToGitHub(c, {
    client_id: c.env.GITHUB_CLIENT_ID,
    client_secret: c.env.GITHUB_CLIENT_SECRET,
    grant_type: "authorization_code",
    code: parsed.value.code,
    code_verifier: parsed.value.code_verifier,
    redirect_uri: parsed.value.redirect_uri,
  });
}

/** POST /oauth/refresh */
export async function handleRefresh(c: HonoCtx): Promise<Response> {
  const parsed = await parseJsonBody(c, refreshBodySchema);
  if (parsed.kind === "error") return parsed.response;

  return forwardToGitHub(c, {
    client_id: c.env.GITHUB_CLIENT_ID,
    client_secret: c.env.GITHUB_CLIENT_SECRET,
    grant_type: "refresh_token",
    refresh_token: parsed.value.refresh_token,
  });
}

// ---------------------------------------------------------------------------

interface ParseOk<T> {
  kind: "ok";
  value: T;
}
interface ParseErr {
  kind: "error";
  response: Response;
}

async function parseJsonBody<T>(
  c: HonoCtx,
  schema: z.ZodType<T>,
): Promise<ParseOk<T> | ParseErr> {
  let raw: unknown;
  try {
    raw = await c.req.json();
  } catch {
    return { kind: "error", response: c.json({ error: "bad_json" }, 400) };
  }
  const parsed = schema.safeParse(raw);
  if (!parsed.success) {
    return {
      kind: "error",
      response: c.json(
        { error: "bad_request", issues: parsed.error.issues },
        400,
      ),
    };
  }
  return { kind: "ok", value: parsed.data };
}

async function forwardToGitHub(
  c: HonoCtx,
  params: Record<string, string>,
): Promise<Response> {
  const body = urlEncode(params);
  let upstream: Response;
  try {
    upstream = await fetch(tokenEndpoint, {
      method: "POST",
      headers: {
        "content-type": "application/x-www-form-urlencoded",
        accept: "application/json",
        "user-agent": "shipped-worker",
      },
      body,
    });
  } catch (err) {
    console.error("oauth: github fetch failed", err);
    return c.json({ error: "github_upstream" }, 502);
  }

  const text = await upstream.text();
  // Proxy GitHub's response body verbatim. GitHub returns `200 + {error:...}`
  // for most OAuth-layer failures, so honor the upstream status even for 2xx
  // error bodies — the device's error parser looks inside the JSON.
  return new Response(text, {
    status: upstream.status,
    headers: {
      "content-type":
        upstream.headers.get("content-type") ?? "application/json",
      "cache-control": "no-store",
    },
  });
}

function urlEncode(params: Record<string, string>): string {
  return Object.entries(params)
    .map(([k, v]) => `${encodeFormComponent(k)}=${encodeFormComponent(v)}`)
    .join("&");
}

function encodeFormComponent(s: string): string {
  // RFC 3986 unreserved set — everything else percent-encoded.
  return encodeURIComponent(s).replace(/[!'()*]/g, (c) => {
    return `%${c.charCodeAt(0).toString(16).toUpperCase()}`;
  });
}
