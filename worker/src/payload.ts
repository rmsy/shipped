/**
 * The silent push's payload (#91), in the contract's form
 * (contract/README.md, "Push payload"). Pure.
 *
 * One push per device for everything one webhook brought it: the commits
 * that count for the accounts the device hears, the "commits didn't count"
 * notice when it hears the pusher, and the accounts whose state changed
 * (#92). A device hears only its own accounts' log rows (`commitsForDevice`).
 */

import {
  PUSH_MAX_COMMITS,
  PUSH_PAYLOAD_MAX_BYTES,
  PUSH_PAYLOAD_VERSION,
  utf8Length,
  type Account,
  type Commit,
  type PushPayload,
  type UncountedNotice,
} from "./contract";
import { mergeRows, type CommitLogRow, type LogCommit } from "./log";

/** A commit as a push brought it. */
export interface PushedCommit {
  readonly id: string;
  /** For the push only, never in the log. */
  readonly message?: string | undefined;
  /** The accounts whose rows of it the push brought. */
  readonly accounts: readonly number[];
}

/**
 * The commits a device hears, each merged from its own accounts' log rows
 * only, as `GET /log` merges them for the keys a device presents: a
 * commit's repo, branches, times, weight, accounts and co-authors are what
 * those rows say. Another account's row of the same commit ID never reaches
 * the device, whether it is the same commit pushed to a repo the device
 * doesn't hear or another commit whose ID starts the same. A commit with no
 * row of the device's accounts is left out.
 *
 * In the push's order (`pushed`); a commit the push didn't bring comes
 * last. A commit has the push's message line only for a device that hears
 * an account the push brought it for: a row of another of the device's
 * accounts may be another commit whose ID starts the same.
 */
export function commitsForDevice(
  rows: readonly CommitLogRow[],
  deviceAccounts: readonly number[],
  pushed: readonly PushedCommit[],
): Commit[] {
  const hears = new Set(deviceAccounts);
  const order = new Map(pushed.map((c, index) => [c.id, { index, c }]));
  const position = (c: LogCommit) => order.get(c.id)?.index ?? pushed.length;
  return mergeRows(rows.filter((r) => hears.has(r.account_id)))
    .sort((a, b) => position(a) - position(b))
    .map((c) => {
      const p = order.get(c.id)?.c;
      return p?.message !== undefined && p.accounts.some((a) => hears.has(a))
        ? { ...c, message: p.message }
        : c;
    });
}

/**
 * The payload for one device: the notice's account and count, always, then
 * its emails, the changed accounts and the commits, each in order until the
 * next would take the whole payload over PUSH_PAYLOAD_MAX_BYTES (or, for
 * commits, past PUSH_MAX_COMMITS). `more` is set when an account or a commit
 * was left out, so the device catches up from the log, which has every
 * commit (without its message line) and the current state of every account
 * it presents a key for. A left-out email doesn't set it: the log never has
 * the emails, so catching up would bring nothing.
 *
 * `accounts` is sent when given, even empty; leave it out for none.
 */
export function buildPushPayload(
  commits: readonly Commit[],
  uncounted?: UncountedNotice,
  accounts?: readonly Account[],
): PushPayload {
  const fittedEmails: string[] = [];
  const fittedAccounts: Account[] = [];
  const fitted: Commit[] = [];
  // Sized with `more: false`, the longer of the two, so setting it after
  // can only shrink the payload.
  const payload = (): PushPayload => ({
    v: PUSH_PAYLOAD_VERSION,
    commits: fitted,
    more: false,
    ...(uncounted !== undefined
      ? { uncounted: { ...uncounted, emails: fittedEmails } }
      : {}),
    ...(accounts !== undefined ? { accounts: fittedAccounts } : {}),
  });
  /** Adds `items` in order while they fit; true when any was left out. */
  const fill = <T>(items: readonly T[], into: T[], cap = Infinity): boolean => {
    for (const item of items) {
      if (into.length === cap) break;
      into.push(item);
      if (utf8Length(JSON.stringify(payload())) > PUSH_PAYLOAD_MAX_BYTES) {
        into.pop();
        break;
      }
    }
    return into.length < items.length;
  };
  fill(uncounted?.emails ?? [], fittedEmails);
  // Both run: a left-out account doesn't stop commits filling the rest.
  const accountsLeftOut = fill(accounts ?? [], fittedAccounts);
  const commitsLeftOut = fill(commits, fitted, PUSH_MAX_COMMITS);
  return { ...payload(), more: accountsLeftOut || commitsLeftOut };
}
