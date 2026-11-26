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

const userSchema = z.object({ login: z.string().min(1) }).passthrough();

const installationsSchema = z
  .object({
    installations: z.array(z.object({ id: z.number().int() }).passthrough()),
  })
  .passthrough();

/** The login of the user the token belongs to. */
export async function fetchUserLogin(
  userToken: string,
): Promise<GitHubResult<string>> {
  const res = await githubUserGet(userToken, "/user", userSchema);
  return res.ok ? { ok: true, data: res.data.login } : res;
}

/**
 * Ids of the GitHub App installations the token can access. Reads one page of
 * 100, the same page the app reads to build its own list.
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
 * GET `path` as the user and validate the body. `unauthorized` means GitHub
 * rejected the token (401/403); `upstream` covers every other failure,
 * including a body that doesn't match `schema`.
 */
async function githubUserGet<T>(
  userToken: string,
  path: string,
  schema: z.ZodType<T>,
): Promise<GitHubResult<T>> {
  const res = await fetch(`https://api.github.com${path}`, {
    headers: {
      authorization: `Bearer ${userToken}`,
      accept: "application/vnd.github+json",
      "user-agent": "shipped-worker",
    },
  });
  if (res.status === 401 || res.status === 403) {
    return { ok: false, reason: "unauthorized" };
  }
  if (!res.ok) {
    return { ok: false, reason: "upstream" };
  }
  // A non-JSON body becomes `undefined`, which no schema here accepts.
  const parsed = schema.safeParse(await res.json().catch(() => undefined));
  return parsed.success
    ? { ok: true, data: parsed.data }
    : { ok: false, reason: "upstream" };
}
