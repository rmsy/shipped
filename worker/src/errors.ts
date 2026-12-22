/**
 * What every route that speaks the contract shares: its error body
 * (contract/README.md, "Errors"), parsing a request into the contract's
 * types or that body, and the clock the rows it writes are stamped with.
 *
 * A failure is answered as `{ code, message? }`, with the status its code is
 * sent with.
 */

import type { Context } from "hono";
import type { ContentfulStatusCode } from "hono/utils/http-status";
import type { z } from "zod";

import {
  LINK_KEYS_HEADER,
  linkKeysHeader,
  type ErrorBody,
  type ErrorCode,
} from "./contract";

/** The status each contract error code is sent with (contract/README.md). */
const ERROR_STATUS: Readonly<Record<ErrorCode, ContentfulStatusCode>> = {
  invalidRequest: 400,
  appCheckFailed: 401,
  badLinkKey: 401,
  githubTokenInvalid: 401,
  notFound: 404,
  needsReconnect: 409,
  conflict: 409,
  appNotInstalled: 422,
  rateLimited: 429,
  internal: 500,
  githubUnreachable: 502,
};

/** An error in the contract's body. `message` is for logs, never shown. */
export function contractError(
  c: Context,
  code: ErrorCode,
  message?: string,
): Response {
  const body: ErrorBody = message === undefined ? { code } : { code, message };
  return c.json(body, ERROR_STATUS[code]);
}

/** The JSON body as `schema` reads it, or the `invalidRequest` answer. */
export async function parseBody<T>(
  c: Context,
  schema: z.ZodType<T>,
): Promise<{ ok: true; data: T } | { ok: false; response: Response }> {
  const raw: unknown = await c.req.json().catch(() => undefined);
  const parsed = schema.safeParse(raw);
  return parsed.success
    ? { ok: true, data: parsed.data }
    : { ok: false, response: contractError(c, "invalidRequest", "body") };
}

/** The link keys in the Shipped-Link-Keys header, or null. */
export function parseLinkKeys(c: Context): readonly string[] | null {
  const parsed = linkKeysHeader.safeParse(c.req.header(LINK_KEYS_HEADER) ?? "");
  return parsed.success ? parsed.data : null;
}

/** Now, in whole seconds since 1970: how the database stamps its rows. */
export function unixNow(): number {
  return Math.floor(Date.now() / 1000);
}
