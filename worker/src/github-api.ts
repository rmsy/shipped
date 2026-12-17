/**
 * GitHub REST calls made with the signed-in user's own token. The Worker has
 * no GitHub credentials of its own, so anything it learns here is limited to
 * what that user can already see.
 */

import { z } from "zod";

export type GitHubFailureReason = "unauthorized" | "upstream";

export type GitHubResult<T> =
  | { readonly ok: true; readonly data: T }
  | { readonly ok: false; readonly reason: GitHubFailureReason };

export interface GitHubUser {
  /** GitHub's numeric user ID, which never changes. */
  readonly id: number;
  /** The username as GitHub spells it today. */
  readonly login: string;
}

const userSchema = z
  .object({ id: z.number().int().positive(), login: z.string().min(1) })
  .passthrough();

const installationsSchema = z
  .object({
    installations: z.array(z.object({ id: z.number().int() }).passthrough()),
  })
  .passthrough();

const emailsSchema = z.array(
  z.object({ email: z.string().min(1), verified: z.boolean() }).passthrough(),
);

/** The user the token belongs to. */
export async function fetchUser(
  userToken: string,
): Promise<GitHubResult<GitHubUser>> {
  const res = await githubUserGet(userToken, "/user", userSchema);
  return res.ok
    ? { ok: true, data: { id: res.data.id, login: res.data.login } }
    : res;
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
    emailsSchema,
    { forbiddenMeansMissing: true },
  );
  if (!res.ok) return res;
  if (res.data === null) return { ok: true, data: null };
  return {
    ok: true,
    data: res.data.filter((e) => e.verified).map((e) => e.email),
  };
}

/**
 * GET `path` as the user and validate the body. `unauthorized` means GitHub
 * rejected the token (401, or a 403 that isn't a rate limit, unless
 * `forbiddenMeansMissing` turns a 403 or 404 into null data); `upstream`
 * covers every other failure: GitHub unreachable, rate-limited, erroring, or
 * returning a body that doesn't match `schema`.
 */
async function githubUserGet<T>(
  userToken: string,
  path: string,
  schema: z.ZodType<T>,
): Promise<GitHubResult<T>>;
async function githubUserGet<T>(
  userToken: string,
  path: string,
  schema: z.ZodType<T>,
  options: { forbiddenMeansMissing: true },
): Promise<GitHubResult<T | null>>;
async function githubUserGet<T>(
  userToken: string,
  path: string,
  schema: z.ZodType<T>,
  options?: { forbiddenMeansMissing: true },
): Promise<GitHubResult<T | null>> {
  const upstream = { ok: false, reason: "upstream" } as const;
  let res: Response;
  try {
    res = await fetch(`https://api.github.com${path}`, {
      headers: {
        authorization: `Bearer ${userToken}`,
        accept: "application/vnd.github+json",
        "user-agent": "shipped-worker",
      },
    });
  } catch {
    return upstream;
  }
  const forbidden = res.status === 403 && !isRateLimited(res);
  if (options?.forbiddenMeansMissing && (forbidden || res.status === 404)) {
    return { ok: true, data: null };
  }
  if (res.status === 401 || forbidden) {
    return { ok: false, reason: "unauthorized" };
  }
  if (!res.ok) {
    return upstream;
  }
  // A non-JSON body becomes `undefined`, which no schema here accepts.
  const parsed = schema.safeParse(await res.json().catch(() => undefined));
  return parsed.success ? { ok: true, data: parsed.data } : upstream;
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
