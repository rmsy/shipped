/**
 * The contract's error body (contract/README.md, "Errors"): every route that
 * speaks the contract answers a failure as `{ code, message? }`, with the
 * status its code is sent with.
 */

import type { Context } from "hono";
import type { ContentfulStatusCode } from "hono/utils/http-status";

import type { ErrorBody, ErrorCode } from "./contract";

/** The status each contract error code is sent with (contract/README.md). */
const ERROR_STATUS: Readonly<Record<ErrorCode, ContentfulStatusCode>> = {
  invalidRequest: 400,
  appCheckFailed: 401,
  badLinkKey: 401,
  githubTokenInvalid: 401,
  notFound: 404,
  needsReconnect: 409,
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
