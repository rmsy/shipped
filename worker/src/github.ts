/**
 * The GitHub webhook (#91): `POST /github/webhook`.
 *
 * 1. The signature is checked first, in constant time, over the raw body;
 *    anything unsigned or wrongly signed is dropped with 401.
 * 2. The time it arrived is stamped once: it is every counted commit's
 *    `receivedAt`, in the log and in every device's push.
 * 3. The body is validated with Zod and dispatched by `X-GitHub-Event`:
 *    - `push`: counted (counting.ts), written to the 7-day log (log.ts) and
 *      sent to every device linked to the accounts it counts for;
 *    - `pull_request`, closed and merged: a possible squash merge's weight
 *      and credit (log.ts, `notePullRequest`);
 *    - the events that say an account lost access (access.ts, #92): the
 *      account loses an installation or is marked for reconnecting, and
 *      its devices are told;
 *    - anything else is acknowledged and ignored.
 * 4. The log is written before the answer, so a failure is a 500 GitHub
 *    shows on the delivery. The pushes go out after it, in `waitUntil`.
 *
 * Neither a body, a commit message nor an email address is ever logged.
 */

import { Hono } from "hono";
import { z } from "zod";

import { ACCESS_EVENTS, handleAccess, tellDevices } from "./access";
import { buildSilentPushPayload, pushToDevice } from "./apns";
import {
  countPush,
  countsNothing,
  pushEmails,
  type Candidate,
  type CountedCommit,
  type Directory,
  type PushInput,
} from "./counting";
import {
  branchName,
  githubUserId,
  repoName,
  toCommitId,
  type Commit,
  type UncountedNotice,
} from "./contract";
import { devicesForAccounts, unixNow, type LinkedDevice } from "./devices";
import { emailHash } from "./email-hash";
import { hex } from "./link-keys";
import type { Env } from "./env";
import {
  notePullRequest,
  writeCounted,
  type LogCommit,
  type LogWrite,
} from "./log";
import { buildPushPayload, commitsForDevice } from "./payload";

/**
 * Constant-time byte-string compare. Workers runtime does not expose
 * `crypto.subtle.timingSafeEqual`, so we XOR every byte and OR-accumulate
 * into a single int. Returns `false` early only on length mismatch, which
 * is itself public information (header length is not secret).
 */
function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) {
    diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  }
  return diff === 0;
}

/** Decode a lower-case hex string to bytes, or return null on malformed input. */
function hexToBytes(text: string): Uint8Array | null {
  if (text.length === 0 || text.length % 2 !== 0) return null;
  const out = new Uint8Array(text.length / 2);
  for (let i = 0; i < out.length; i += 1) {
    const hi = parseInt(text[i * 2] ?? "", 16);
    const lo = parseInt(text[i * 2 + 1] ?? "", 16);
    if (Number.isNaN(hi) || Number.isNaN(lo)) return null;
    out[i] = (hi << 4) | lo;
  }
  return out;
}

/**
 * Verify the `X-Hub-Signature-256` header. The header format is
 * `sha256=<hex>`; we HMAC the raw body with the shared secret and compare.
 *
 * All failures return false — caller should NOT leak the specific reason.
 */
export async function verifyWebhookSignature(
  rawBody: string,
  signatureHeader: string | null,
  secret: string,
): Promise<boolean> {
  if (!signatureHeader) return false;
  if (!signatureHeader.startsWith("sha256=")) return false;

  const providedHex = signatureHeader.slice("sha256=".length);
  const providedBytes = hexToBytes(providedHex);
  if (!providedBytes) return false;

  return timingSafeEqual(await hmacSha256(rawBody, secret), providedBytes);
}

/** HMAC-SHA256 of the body with the webhook secret. */
async function hmacSha256(body: string, secret: string): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return new Uint8Array(
    await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body)),
  );
}

/** The MAC as lower-case hex, as GitHub sends it after `sha256=`. */
export async function computeHmacHex(
  rawBody: string,
  secret: string,
): Promise<string> {
  return hex(await hmacSha256(rawBody, secret));
}

// ---------------------------------------------------------------------------
// Bodies
// ---------------------------------------------------------------------------

const installation = z.object({ id: z.number().int().positive() });

// A bot's login ("renovate[bot]") can be longer than a user's, so no cap.
const user = z.object({
  id: githubUserId,
  login: z.string().min(1),
  type: z.string().optional(),
});

const repository = z.object({
  full_name: repoName,
  default_branch: branchName,
});

/** A full commit SHA: 40 hex characters, or 64 in a SHA-256 repo. */
const sha = z.string().regex(/^(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64})$/);

/** A `push` delivery: only what counting reads. Unknown keys are ignored. */
export const pushEventSchema = z.object({
  ref: z.string().min(1),
  deleted: z.boolean().default(false),
  installation,
  repository,
  sender: user,
  commits: z.array(
    z.object({
      id: sha,
      distinct: z.boolean(),
      message: z.string(),
      author: z.object({
        // GitHub's schema allows null for both.
        email: z.string().nullish(),
        username: z.string().nullish(),
      }),
    }),
  ),
});

/** Any `pull_request` delivery: its action decides whether to read more. */
const pullRequestActionSchema = z.object({ action: z.string() });

/** A closed `pull_request` delivery: only what a squash merge needs. */
export const pullRequestClosedSchema = z.object({
  action: z.literal("closed"),
  installation,
  repository,
  pull_request: z.object({
    merged: z.boolean().nullish(),
    merge_commit_sha: sha.nullish(),
    commits: z.number().int().nonnegative(),
    user,
    base: z.object({ ref: z.string().min(1) }),
  }),
});

export type PushEvent = z.infer<typeof pushEventSchema>;
export type PullRequestClosedEvent = z.infer<typeof pullRequestClosedSchema>;

// ---------------------------------------------------------------------------
// The route
// ---------------------------------------------------------------------------

interface GitHubEnv {
  Bindings: Env;
}

export const github = new Hono<GitHubEnv>();

/** What one delivery sends: commits for devices, and the notice. */
export interface Outgoing {
  readonly commits: readonly Commit[];
  readonly uncounted?: UncountedNotice | undefined;
}

github.post("/webhook", async (c) => {
  // Stamped before anything else: the time GitHub's push reached us.
  const receivedAt = unixNow();
  const raw = await c.req.text();
  const valid = await verifyWebhookSignature(
    raw,
    c.req.header("x-hub-signature-256") ?? null,
    c.env.GITHUB_WEBHOOK_SECRET,
  );
  if (!valid) return c.json({ error: "bad_signature" }, 401);

  const eventName = c.req.header("x-github-event");
  const deliveryId = c.req.header("x-github-delivery");
  if (!eventName || !deliveryId) {
    return c.json({ error: "missing_headers" }, 400);
  }
  const access = ACCESS_EVENTS.has(eventName);
  if (!access && eventName !== "push" && eventName !== "pull_request") {
    // `ping` on install, `installation_repositories` (GitHub stops sending
    // pushes from repos it took away: see "Lost access" in the README), and
    // anything else the App is sent.
    return c.json({ ok: true });
  }

  let body: unknown;
  try {
    body = JSON.parse(raw);
  } catch {
    return c.json({ error: "invalid_body" }, 400);
  }

  if (access) {
    const lost = await handleAccess(c.env.DB, eventName, body, receivedAt);
    if (!lost.ok) return c.json({ error: "invalid_body" }, 400);
    const { changed } = lost;
    if (changed.length > 0) {
      c.executionCtx.waitUntil(
        linkedDevices(
          c.env.DB,
          changed.map((a) => a.id),
        ).then((devices) => tellDevices(c.env, deliveryId, changed, devices)),
      );
    }
    return c.json({ ok: true });
  }

  let outgoing: Outgoing | null;
  if (eventName === "push") {
    const push = pushEventSchema.safeParse(body);
    if (!push.success) return c.json({ error: "invalid_body" }, 400);
    outgoing = await handlePush(
      c.env.DB,
      c.env.EMAIL_HASH_KEY,
      push.data,
      receivedAt,
    );
  } else {
    const action = pullRequestActionSchema.safeParse(body);
    if (!action.success) return c.json({ error: "invalid_body" }, 400);
    if (action.data.action !== "closed") return c.json({ ok: true });
    const pr = pullRequestClosedSchema.safeParse(body);
    if (!pr.success) return c.json({ error: "invalid_body" }, 400);
    outgoing = await handlePullRequest(c.env.DB, pr.data);
  }

  if (outgoing !== null) {
    c.executionCtx.waitUntil(deliver(c.env, deliveryId, outgoing));
  }
  return c.json({ ok: true });
});

// ---------------------------------------------------------------------------
// push
// ---------------------------------------------------------------------------

/**
 * Counts a push and writes it to the log. Answers what to send, or null
 * when nothing counted and nothing is to be said.
 */
export async function handlePush(
  db: D1Database,
  emailHashKey: string,
  event: PushEvent,
  receivedAt: number,
): Promise<Outgoing | null> {
  const push: PushInput = {
    ref: event.ref,
    deleted: event.deleted,
    repo: event.repository.full_name,
    defaultBranch: event.repository.default_branch,
    sender: event.sender,
    commits: event.commits,
  };
  if (countsNothing(push)) return null;

  const { candidates, emailAccounts } = await directoryFor(
    db,
    emailHashKey,
    event.installation.id,
    pushEmails(push),
  );
  const count = countPush(push, { candidates, emailAccounts }, receivedAt);
  const logged = await writeCounted(
    db,
    count.commits.flatMap((commit) => logWrites(commit)),
    count.squash,
  );
  if (logged.length === 0 && count.uncounted === undefined) return null;
  return {
    commits: inPushOrder(logged, count.commits),
    uncounted: count.uncounted,
  };
}

/**
 * The accounts that can hear the installation, and which of them own the
 * push's normalized non-no-reply addresses (`pushEmails`): each address is
 * hashed with the key and compared with the stored hashes. One round trip.
 */
async function directoryFor(
  db: D1Database,
  key: string,
  installationId: number,
  emails: readonly string[],
): Promise<Directory> {
  const byHash = new Map(
    await Promise.all(
      emails.map(
        async (email) => [await emailHash(key, email), email] as const,
      ),
    ),
  );
  const [candidates, owners] = await db.batch([
    db
      .prepare(
        `SELECT a.id, a.login
           FROM accounts a
           JOIN account_installations i ON i.account_id = a.id
          WHERE i.installation_id = ?1`,
      )
      .bind(installationId),
    db
      .prepare(
        `SELECT e.account_id, e.email_hash
           FROM account_emails e
           JOIN account_installations i ON i.account_id = e.account_id
          WHERE i.installation_id = ?1
            AND e.email_hash IN (SELECT value FROM json_each(?2))`,
      )
      .bind(installationId, JSON.stringify([...byHash.keys()])),
  ]);
  const emailAccounts = new Map<string, number[]>();
  for (const r of (owners?.results ?? []) as {
    account_id: number;
    email_hash: string;
  }[]) {
    const email = byHash.get(r.email_hash);
    if (email === undefined) continue;
    emailAccounts.set(email, [
      ...(emailAccounts.get(email) ?? []),
      r.account_id,
    ]);
  }
  return {
    candidates: (candidates?.results ?? []) as Candidate[],
    emailAccounts,
  };
}

/** The log rows for a counted commit: one per account. */
function logWrites(commit: CountedCommit): LogWrite[] {
  const coAuthors = new Set(commit.coAuthors);
  return commit.accounts.map((account) => ({
    account,
    id: commit.id,
    repo: commit.repo,
    branch: commit.branch,
    defaultBranch: commit.defaultBranch,
    receivedAt: commit.receivedAt,
    landedAt: commit.landedAt,
    weight: 1,
    squash: false,
    coAuthor: coAuthors.has(account),
  }));
}

/**
 * The commits as the log now holds them, in the push's order, each with its
 * message line from the push. A squash merge the push completed and that
 * counted for no one else is last.
 */
function inPushOrder(
  logged: readonly LogCommit[],
  counted: readonly CountedCommit[],
): Commit[] {
  const pushed = new Map(
    counted.map((c, index) => [c.id, { index, message: c.message }]),
  );
  const position = (c: LogCommit) => pushed.get(c.id)?.index ?? counted.length;
  return [...logged]
    .sort((a, b) => position(a) - position(b))
    .map((c) => {
      const message = pushed.get(c.id)?.message;
      return message !== undefined ? { ...c, message } : c;
    });
}

// ---------------------------------------------------------------------------
// pull_request
// ---------------------------------------------------------------------------

/**
 * A merged pull request of more than one commit into the default branch,
 * opened by a linked account that can hear the repo: a possible squash
 * merge (see `notePullRequest`). Answers the raised commit to send again
 * when its push came first and brought it alone.
 */
export async function handlePullRequest(
  db: D1Database,
  event: PullRequestClosedEvent,
): Promise<Outgoing | null> {
  const pr = event.pull_request;
  if (
    pr.merged !== true ||
    !pr.merge_commit_sha ||
    pr.commits < 2 ||
    pr.base.ref !== event.repository.default_branch
  ) {
    return null;
  }
  const linked = await db
    .prepare(
      `SELECT 1 FROM account_installations
        WHERE account_id = ?1 AND installation_id = ?2`,
    )
    .bind(pr.user.id, event.installation.id)
    .first();
  if (linked === null) return null;

  const raised = await notePullRequest(db, {
    id: toCommitId(pr.merge_commit_sha),
    repo: event.repository.full_name,
    defaultBranch: event.repository.default_branch,
    author: pr.user.id,
    commits: pr.commits,
  });
  return raised !== null ? { commits: [raised] } : null;
}

// ---------------------------------------------------------------------------
// Sending
// ---------------------------------------------------------------------------

/**
 * One silent push per device linked to any account the delivery counted
 * for, or to the pusher when there is a notice. Failures are left to the
 * device's catch-up from the log.
 */
export async function deliver(
  env: Env,
  deliveryId: string,
  outgoing: Outgoing,
): Promise<void> {
  const accountIds = new Set(outgoing.commits.flatMap((c) => c.accounts));
  if (outgoing.uncounted !== undefined) {
    accountIds.add(outgoing.uncounted.account);
  }
  const devices = await linkedDevices(env.DB, [...accountIds]);
  const sends = devices.flatMap((device) => {
    const payload = payloadFor(device, outgoing);
    return payload === null
      ? []
      : [pushToDevice(env, device, buildSilentPushPayload(payload))];
  });
  const outcomes = await Promise.allSettled(sends);
  for (const o of outcomes) {
    if (o.status === "rejected")
      console.error("webhook: push failed", o.reason);
  }
  const sent = outcomes.filter(
    (o) => o.status === "fulfilled" && o.value.kind === "sent",
  ).length;
  console.log(
    `webhook ${deliveryId}: ${outgoing.commits.length} commits, ` +
      `pushed ${sent} of ${sends.length} devices`,
  );
}

/** The most account IDs one `devicesForAccounts` query binds (D1's limit). */
const ACCOUNTS_PER_QUERY = 100;

/**
 * `devicesForAccounts` for any number of accounts: queried in groups D1
 * accepts, a device in several groups merged into one with all its accounts.
 */
async function linkedDevices(
  db: D1Database,
  accountIds: readonly number[],
): Promise<LinkedDevice[]> {
  const groups: number[][] = [];
  for (let i = 0; i < accountIds.length; i += ACCOUNTS_PER_QUERY) {
    groups.push(accountIds.slice(i, i + ACCOUNTS_PER_QUERY));
  }
  const byDevice = new Map<string, LinkedDevice>();
  for (const found of await Promise.all(
    groups.map((ids) => devicesForAccounts(db, ids)),
  )) {
    for (const device of found) {
      const known = byDevice.get(device.deviceId);
      byDevice.set(
        device.deviceId,
        known === undefined
          ? device
          : {
              ...known,
              accountIds: [...known.accountIds, ...device.accountIds].sort(
                (a, b) => a - b,
              ),
            },
      );
    }
  }
  return [...byDevice.values()];
}

function payloadFor(device: LinkedDevice, outgoing: Outgoing) {
  const commits = commitsForDevice(outgoing.commits, device.accountIds);
  const uncounted =
    outgoing.uncounted !== undefined &&
    device.accountIds.includes(outgoing.uncounted.account)
      ? outgoing.uncounted
      : undefined;
  if (commits.length === 0 && uncounted === undefined) return null;
  return buildPushPayload(commits, uncounted);
}
