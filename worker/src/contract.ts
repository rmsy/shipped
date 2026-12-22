/**
 * The wire formats the app and the Worker share: the push payload, the
 * 7-day log, the account and device calls, and the one error body.
 *
 * Frozen once #86 merged. The app and the Worker ship separately, so a
 * change here must keep working with the previous version of the other
 * side: add fields as optional, add no new values to an enum the other side
 * already reads, and never reuse a field. See contract/README.md, which
 * describes each format, and contract/fixtures/, which both test suites
 * decode. The Swift side is ios/Shared/Models/Wire/.
 *
 * Conventions:
 *  - Keys are camelCase.
 *  - Times are whole Unix seconds (UTC).
 *  - An optional field is left out when it has no value; null is never sent.
 *  - Objects ignore keys they don't know, so a newer sender is understood.
 */

import { z } from "zod";

// ---------------------------------------------------------------------------
// Building blocks
// ---------------------------------------------------------------------------

/** Whole Unix seconds. */
export const unixTime = z.number().int().nonnegative();

/**
 * One form of commit ID everywhere (push, log, the device's day records):
 * the first 12 hex characters of the commit's SHA, lower case.
 */
export const COMMIT_ID_LENGTH = 12;
export const commitId = z
  .string()
  .regex(new RegExp(`^[0-9a-f]{${COMMIT_ID_LENGTH}}$`));

/** Turns a full SHA from GitHub into the contract's commit ID. */
export function toCommitId(sha: string): string {
  return sha.slice(0, COMMIT_ID_LENGTH).toLowerCase();
}

/** GitHub's numeric user ID. Usernames can change; this never does. */
export const githubUserId = z.number().int().positive();

/** A GitHub username, as GitHub spells it today. */
export const githubLogin = z.string().min(1).max(39);

/**
 * "owner/name", as GitHub spells it. Compare case-insensitively. Owners
 * can hold an underscore (Enterprise Managed Users).
 */
export const repoName = z.string().regex(/^[A-Za-z0-9_-]+\/[A-Za-z0-9._-]+$/);

/**
 * A git branch name, without "refs/heads/". No length cap: the push's byte
 * budget decides what fits.
 */
export const branchName = z.string().min(1);

/** A link key: 256 random bits, base64url without padding. */
export const linkKey = z.string().regex(/^[A-Za-z0-9_-]{43}$/);

/** A device's own random ID, made once on install and never synced. */
export const deviceId = z.uuid();

/** An APNs device token, hex. */
export const pushToken = z.string().regex(/^[0-9a-f]{64,200}$/);

export const pushEnvironment = z.enum(["production", "sandbox"]);

/**
 * What a device wants to hear: the user's notification choice, or "never"
 * when this device's switch or iOS turned notifications off.
 */
export const pushMode = z.enum(["everyCommit", "bigMoments", "never"]);

/**
 * A linked account's state on the Worker. "appNotInstalled": the account
 * reaches no installation of the GitHub App, so there is nothing to
 * reconnect to. "removed" tells the user's other devices that the account
 * was removed, before iCloud does.
 */
export const accountState = z.enum([
  "active",
  "needsReconnect",
  "appNotInstalled",
  "removed",
]);

export const account = z.object({
  id: githubUserId,
  login: githubLogin,
  state: accountState,
});

// ---------------------------------------------------------------------------
// Commits
// ---------------------------------------------------------------------------

/** The first line of a commit message is cut to this many UTF-8 bytes. */
export const MESSAGE_LINE_MAX_BYTES = 100;

const utf8 = new TextEncoder();

/** Byte length of a string as UTF-8. */
export function utf8Length(s: string): number {
  return utf8.encode(s).length;
}

/** Line breaks git, editors and Unicode use. */
const LINE_BREAK = /\r\n|\r|\n|\u2028|\u2029/;

/**
 * Cuts a commit message to its first line, at most MESSAGE_LINE_MAX_BYTES
 * of UTF-8, never inside a character. Undefined when that line is blank,
 * so the field is left out.
 */
export function messageLine(message: string): string | undefined {
  const first = (message.split(LINE_BREAK, 1)[0] ?? "").trim();
  let out = "";
  let bytes = 0;
  for (const ch of first) {
    const point = ch.codePointAt(0) ?? 0;
    const size = point < 0x80 ? 1 : point < 0x800 ? 2 : point < 0x10000 ? 3 : 4;
    if (bytes + size > MESSAGE_LINE_MAX_BYTES) break;
    out += ch;
    bytes += size;
  }
  return out === "" ? undefined : out;
}

export const commitMessageLine = z
  .string()
  .min(1)
  .refine((s) => !LINE_BREAK.test(s), "one line")
  .refine((s) => utf8Length(s) <= MESSAGE_LINE_MAX_BYTES, "too long");

/**
 * One counted commit, as the push and the log carry it.
 *
 * A commit pushed to a branch and merged later arrives twice: first with
 * `receivedAt`, then again, on the default branch, with `landedAt`. A
 * commit pushed straight to the default branch has both, equal. A squash
 * merge can arrive again with a higher `weight`. The device keeps the
 * earliest of each time and the highest weight.
 */
const commitFields = z.object({
  id: commitId,
  repo: repoName,
  /** The branch it arrived on. */
  branch: branchName,
  /** The repo's default branch when it arrived. */
  defaultBranch: branchName,
  /** When GitHub received the push that first brought this commit. */
  receivedAt: unixTime,
  /** When GitHub received the push that brought it to the default branch. */
  landedAt: unixTime.optional(),
  /** 1, or a squash merge's pull request commit count. */
  weight: z.number().int().min(1),
  squash: z.boolean(),
  /** The linked accounts it counts for: author, co-authors, or PR author. */
  accounts: z.array(githubUserId).min(1),
  /**
   * Of `accounts`, those named only in a Co-authored-by line: not its
   * author, nor the pull request's author for a squash. Always sent, empty
   * when there are none. The device stops counting these when co-authored
   * commits are turned off.
   */
  coAuthors: z.array(githubUserId),
  /** First line of the commit message. Push only: never in the log. */
  message: commitMessageLine.optional(),
});

/** Every co-author is one of the commit's accounts. */
function coAuthorsAreAccounts(c: {
  accounts: number[];
  coAuthors: number[];
}): boolean {
  return c.coAuthors.every((id) => c.accounts.includes(id));
}

export const commit = commitFields.refine(
  coAuthorsAreAccounts,
  "every co-author is one of its accounts",
);

// ---------------------------------------------------------------------------
// Push payload
// ---------------------------------------------------------------------------

/** The push payload's key, beside `aps`. */
export const PUSH_PAYLOAD_KEY = "shipped";

/** The push payload's version. A device that doesn't know it catches up. */
export const PUSH_PAYLOAD_VERSION = 1;

/** Apple's limit for a whole notification payload. */
export const APNS_MAX_BYTES = 4096;

/**
 * The most the `shipped` value may take, encoded as compact JSON. The rest
 * of APNS_MAX_BYTES is left for the `aps` dictionary and the key itself.
 */
export const PUSH_PAYLOAD_MAX_BYTES = 3584;

/**
 * The most the `aps` dictionary may take, as compact UTF-8 JSON. With the
 * `shipped` value at its limit and the key itself, the notification stays
 * within APNS_MAX_BYTES. Whoever builds a visible alert cuts its text by
 * bytes, not characters.
 */
export const APS_MAX_BYTES = 480;

/** The most commits one push carries, whatever their size. */
export const PUSH_MAX_COMMITS = 20;

/** The most emails one "commits didn't count" notice carries. */
export const UNCOUNTED_MAX_EMAILS = 3;

/**
 * "Commits didn't count": the pusher is a linked account, and commits in
 * the push have an author email that matches no GitHub account.
 */
export const uncountedNotice = z.object({
  /** The linked account that pushed. */
  account: githubUserId,
  /** How many commits didn't count. */
  count: z.number().int().min(1),
  /** The author emails, at most UNCOUNTED_MAX_EMAILS of them. */
  emails: z.array(z.string().min(1)).max(UNCOUNTED_MAX_EMAILS),
});

export const pushPayloadSchema = z
  .object({
    v: z.literal(PUSH_PAYLOAD_VERSION),
    commits: z.array(commit).max(PUSH_MAX_COMMITS),
    /**
     * Something was left out to fit the size limit: the device should catch
     * up from the log. Commits left out of a push lose their message line.
     */
    more: z.boolean(),
    uncounted: uncountedNotice.optional(),
    /** Accounts whose state changed. */
    accounts: z.array(account).optional(),
  })
  .refine(
    (p) => utf8Length(JSON.stringify(p)) <= PUSH_PAYLOAD_MAX_BYTES,
    `over ${PUSH_PAYLOAD_MAX_BYTES} bytes`,
  );

// ---------------------------------------------------------------------------
// The 7-day log
// ---------------------------------------------------------------------------

/**
 * `GET /log`. The link keys go in the LINK_KEYS_HEADER, never the URL. The
 * query's `since` is the `asOf` of the device's last answer; without it
 * the answer holds all 7 days.
 */
export const LINK_KEYS_HEADER = "Shipped-Link-Keys";
export const LINK_KEYS_MAX = 10;

/** Parses the LINK_KEYS_HEADER value: keys separated by commas. */
export const linkKeysHeader = z
  .string()
  .transform((s) => s.split(",").map((k) => k.trim()))
  .pipe(z.array(linkKey).min(1).max(LINK_KEYS_MAX));

export const logQuerySchema = z.object({
  since: z.coerce.number().pipe(unixTime).optional(),
});

export const LOG_RESPONSE_VERSION = 1;

export const logResponseSchema = z.object({
  v: z.literal(LOG_RESPONSE_VERSION),
  /** Pass this back as `since` to fetch only what was written after it. */
  asOf: unixTime,
  /**
   * Commits written or changed since `since`. One entry per commit: its
   * `accounts` lists every presented account it counts for. No `message`.
   */
  commits: z.array(
    commitFields
      .omit({ message: true })
      .refine(coAuthorsAreAccounts, "every co-author is one of its accounts"),
  ),
  /**
   * The accounts whose keys were valid. A key the Worker refused has no
   * entry, so the device can mark that account.
   */
  accounts: z.array(account),
});

// ---------------------------------------------------------------------------
// Accounts
// ---------------------------------------------------------------------------

/**
 * `POST /accounts/connect`: the user token from Shipped's own sign-in. The
 * link keys the device already holds may go in LINK_KEYS_HEADER (#317).
 */
export const connectRequestSchema = z.object({
  githubToken: z.string().min(1),
});

/**
 * The account, and a new link key for it, whose hash is all the Worker
 * keeps. No key when one the device sent is already the account's: the
 * device keeps that one (#317).
 */
export const connectResponseSchema = z.object({
  account,
  linkKey: linkKey.optional(),
});

/** `POST /accounts/:id/refresh`, with the link key in LINK_KEYS_HEADER. */
export const refreshRequestSchema = z.object({
  githubToken: z.string().min(1),
});

export const refreshResponseSchema = z.object({
  account,
});

/**
 * `DELETE /accounts/:id`, with the link key in LINK_KEYS_HEADER: no body,
 * and 204 on success. A device finishing a removal made earlier, on another
 * device, sends when it was made: the Worker answers `conflict` and deletes
 * nothing if the account was connected after that (#419).
 */
export const removeQuerySchema = z.object({
  // Digits alone, at most ten: an empty value would read as 0 and always
  // conflict, and milliseconds would never.
  removedAt: z
    .string()
    .regex(/^[0-9]{1,10}$/)
    .transform(Number)
    .pipe(unixTime)
    .optional(),
});

// ---------------------------------------------------------------------------
// Devices
// ---------------------------------------------------------------------------

/**
 * `POST /device/register`. Registering again replaces the device's links
 * with this set of keys. A new push token for the same `deviceId` replaces
 * the old one.
 */
export const registerRequestSchema = z.object({
  deviceId,
  pushToken,
  environment: pushEnvironment,
  linkKeys: z.array(linkKey).min(1).max(LINK_KEYS_MAX),
});

/** Why the Worker refused one link key at registration. */
export const refusedKeyCode = z.enum([
  "badLinkKey",
  "needsReconnect",
  "appNotInstalled",
]);

/** One result per link key, in the order the keys were sent. */
export const registerResultSchema = z.discriminatedUnion("status", [
  z.object({ status: z.literal("linked"), account }),
  z.object({ status: z.literal("refused"), code: refusedKeyCode }),
]);

export const registerResponseSchema = z.object({
  results: z.array(registerResultSchema),
});

/**
 * `PUT /device/state`, with the device's link keys in LINK_KEYS_HEADER.
 * Stored exactly as sent: a field left out clears it.
 */
export const deviceStateRequestSchema = z.object({
  deviceId,
  pushMode,
  /** Today's goal is met until this time (the next day end). */
  goalMetUntil: unixTime.optional(),
  /** Commits still needed today, as the device counts them. */
  commitsLeft: z.number().int().nonnegative().optional(),
});

// `DELETE /device/:pushToken`: no body, and 204 on success.

// ---------------------------------------------------------------------------
// Errors
// ---------------------------------------------------------------------------

export const errorCode = z.enum([
  /** The body or query failed validation (400). */
  "invalidRequest",
  /** App Check was missing or invalid (401). */
  "appCheckFailed",
  /** A link key is unknown, or its account was removed (401). */
  "badLinkKey",
  /** GitHub no longer lets Shipped read this account (409). */
  "needsReconnect",
  /** The account was connected after the removal being finished (409). */
  "conflict",
  /** The GitHub token sent to connect or refresh was refused (401). */
  "githubTokenInvalid",
  /** The token reaches no installation of the Shipped GitHub App (422). */
  "appNotInstalled",
  /** No such account or device (404). */
  "notFound",
  /** GitHub didn't answer, or answered with an error (502). */
  "githubUnreachable",
  /** Too many requests; see retryAfter (429). */
  "rateLimited",
  /** Anything else (500). */
  "internal",
]);

/** Every error from the Worker to the app has this body. */
export const errorBodySchema = z.object({
  code: errorCode,
  /** For logs and debugging. Never shown to the user. */
  message: z.string().optional(),
  /** Seconds to wait before trying again. */
  retryAfter: z.number().int().nonnegative().optional(),
});

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

export type Account = z.infer<typeof account>;
export type AccountState = z.infer<typeof accountState>;
export type Commit = z.infer<typeof commit>;
export type UncountedNotice = z.infer<typeof uncountedNotice>;
export type PushPayload = z.infer<typeof pushPayloadSchema>;
export type LogResponse = z.infer<typeof logResponseSchema>;
export type ConnectRequest = z.infer<typeof connectRequestSchema>;
export type ConnectResponse = z.infer<typeof connectResponseSchema>;
export type RefreshRequest = z.infer<typeof refreshRequestSchema>;
export type RefreshResponse = z.infer<typeof refreshResponseSchema>;
export type RegisterRequest = z.infer<typeof registerRequestSchema>;
export type RegisterResult = z.infer<typeof registerResultSchema>;
export type RegisterResponse = z.infer<typeof registerResponseSchema>;
export type DeviceStateRequest = z.infer<typeof deviceStateRequestSchema>;
export type PushEnvironment = z.infer<typeof pushEnvironment>;
export type PushMode = z.infer<typeof pushMode>;
export type ErrorCode = z.infer<typeof errorCode>;
export type ErrorBody = z.infer<typeof errorBodySchema>;
