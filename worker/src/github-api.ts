/**
 * GitHub REST calls about a user token the app sent. `checkUserToken` asks as
 * the Shipped GitHub App (its client ID and secret) whether the App issued
 * the token, and who to. The others are made with the token itself, so
 * anything they learn is limited to what that user can already see.
 */

import { z } from "zod";

import type { Env } from "./env";

export type GitHubFailureReason = "unauthorized" | "upstream";

export type GitHubResult<T> =
  | { readonly ok: true; readonly data: T }
  | { readonly ok: false; readonly reason: GitHubFailureReason };

const UPSTREAM = { ok: false, reason: "upstream" } as const;

export interface GitHubUser {
  /** GitHub's numeric user ID, which never changes. */
  readonly id: number;
  /** The username as GitHub spells it today. */
  readonly login: string;
}

const userSchema = z
  .object({ id: z.number().int().positive(), login: z.string().min(1) })
  .passthrough();

const tokenCheckSchema = z.object({ user: userSchema }).passthrough();

const installationsSchema = z
  .object({
    installations: z.array(z.object({ id: z.number().int() }).passthrough()),
  })
  .passthrough();

const emailsSchema = z.array(
  z.object({ email: z.string().min(1), verified: z.boolean() }).passthrough(),
);

/**
 * The user the token belongs to, once GitHub says the Shipped GitHub App
 * issued it (#388). `GET /user` answers for any App's token, so it can't
 * tell. `unauthorized` (404, or 422 for something that isn't a token) covers
 * a token that another App issued, that expired or that was revoked. Every
 * other failure is `upstream`: a 401 or 403 here is about the Worker's own
 * credentials or a rate limit, and says nothing about the token.
 */
export async function checkUserToken(
  env: Pick<Env, "GITHUB_CLIENT_ID" | "GITHUB_CLIENT_SECRET">,
  userToken: string,
): Promise<GitHubResult<GitHubUser>> {
  const { GITHUB_CLIENT_ID: id, GITHUB_CLIENT_SECRET: secret } = env;
  const res = await githubFetch(
    `/applications/${encodeURIComponent(id)}/token`,
    `Basic ${btoa(`${id}:${secret}`)}`,
    { access_token: userToken },
  );
  if (res?.status === 404 || res?.status === 422) {
    return { ok: false, reason: "unauthorized" };
  }
  if (!res?.ok) {
    console.error("github: token check failed", res?.status ?? "unreachable");
    return UPSTREAM;
  }
  const check = await parseAnswer(res, tokenCheckSchema);
  if (!check.ok) return check;
  const { user } = check.data;
  return { ok: true, data: { id: user.id, login: user.login } };
}

/**
 * Ids of the Shipped GitHub App installations the token can access. A user
 * token from a GitHub App only ever lists that App's installations. Reads one
 * page of 100, the same page the app reads to build its own list.
 */
export async function fetchAccessibleInstallationIds(
  userToken: string,
): Promise<GitHubResult<ReadonlySet<number>>> {
  const res = await githubUserGet(
    userToken,
    "/user/installations?per_page=100",
    installationsSchema,
  );
  return res.ok
    ? { ok: true, data: new Set(res.data.installations.map((i) => i.id)) }
    : res;
}

/**
 * The user's verified email addresses, for matching commit authors and
 * co-authors who don't use their noreply address. Null when GitHub won't
 * list them (403 or 404: the App's "Email addresses" permission wasn't
 * granted), so a caller can keep what it had instead of failing the whole
 * connect. Unverified addresses are dropped: anyone can add one to their
 * account.
 */
export async function fetchVerifiedEmails(
  userToken: string,
): Promise<GitHubResult<readonly string[] | null>> {
  const res = await githubUserGet(
    userToken,
    "/user/emails?per_page=100",
    emailsSchema.nullable(),
    { data: null },
  );
  if (!res.ok) return res;
  return {
    ok: true,
    data: res.data?.filter((e) => e.verified).map((e) => e.email) ?? null,
  };
}

/**
 * GET `path` as the user and validate the body. `unauthorized` means GitHub
 * rejected the token (401, or a 403 that isn't a rate limit); `upstream`
 * covers every other failure: GitHub unreachable, rate-limited, erroring, or
 * returning a body that doesn't match `schema`. With `ifMissing`, a 403
 * that isn't a rate limit, or a 404, answers `ifMissing.data` instead: the
 * App lacks the permission, but the token is good.
 */
async function githubUserGet<T>(
  userToken: string,
  path: string,
  schema: z.ZodType<T>,
  ifMissing?: { readonly data: T },
): Promise<GitHubResult<T>> {
  const res = await githubFetch(path, `Bearer ${userToken}`);
  if (res === null) return UPSTREAM;
  const forbidden = res.status === 403 && !isRateLimited(res);
  if (ifMissing && (forbidden || res.status === 404)) {
    return { ok: true, data: ifMissing.data };
  }
  if (res.status === 401 || forbidden) {
    return { ok: false, reason: "unauthorized" };
  }
  return res.ok ? parseAnswer(res, schema) : UPSTREAM;
}

/** GitHub's answer to a GET, or to a POST of `body`; null if unreachable. */
async function githubFetch(
  path: string,
  authorization: string,
  body?: unknown,
): Promise<Response | null> {
  const headers = {
    authorization,
    accept: "application/vnd.github+json",
    "user-agent": "shipped-worker",
  };
  try {
    return await fetch(
      `https://api.github.com${path}`,
      body === undefined
        ? { headers }
        : {
            method: "POST",
            headers: { ...headers, "content-type": "application/json" },
            body: JSON.stringify(body),
          },
    );
  } catch {
    return null;
  }
}

/** The body as `schema` reads it; `upstream` when it doesn't match. */
async function parseAnswer<T>(
  res: Response,
  schema: z.ZodType<T>,
): Promise<GitHubResult<T>> {
  // A non-JSON body becomes `undefined`, which no schema here accepts.
  const parsed = schema.safeParse(await res.json().catch(() => undefined));
  return parsed.success ? { ok: true, data: parsed.data } : UPSTREAM;
}

/**
 * GitHub answers rate limits with 403 as well as 429. The token is still
 * good, so those must not be reported as `unauthorized`.
 */
function isRateLimited(res: Response): boolean {
  return (
    res.headers.get("x-ratelimit-remaining") === "0" ||
    res.headers.has("retry-after")
  );
}
