/**
 * The silent push's payload (#91), in the contract's form
 * (contract/README.md, "Push payload"). Pure.
 *
 * One push per device for everything one webhook brought it: the commits
 * that count for the accounts the device hears, the "commits didn't count"
 * notice when it hears the pusher, and the accounts whose state changed
 * (#92). A device hears only its own accounts: a commit's `accounts` and
 * `coAuthors` are cut to them, as the log does for the keys a device
 * presents.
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

/**
 * The commits a device hears, with their accounts cut to the device's.
 * A commit none of whose accounts the device hears is left out.
 */
export function commitsForDevice(
  commits: readonly Commit[],
  deviceAccounts: readonly number[],
): Commit[] {
  const hears = new Set(deviceAccounts);
  const out: Commit[] = [];
  for (const c of commits) {
    const accounts = c.accounts.filter((id) => hears.has(id));
    if (accounts.length === 0) continue;
    out.push({
      ...c,
      accounts,
      coAuthors: c.coAuthors.filter((id) => hears.has(id)),
    });
  }
  return out;
}

/**
 * The payload for one device: the notice, always, then the changed
 * accounts, then commits, each in order until the next would take the
 * whole payload over PUSH_PAYLOAD_MAX_BYTES (or, for commits, past
 * PUSH_MAX_COMMITS). `more` is set when anything was left out, so the
 * device catches up from the log, which has every commit (without its
 * message line) and the current state of every account it presents a key
 * for.
 *
 * `accounts` is sent when given, even empty; leave it out for none.
 */
export function buildPushPayload(
  commits: readonly Commit[],
  uncounted?: UncountedNotice,
  accounts?: readonly Account[],
): PushPayload {
  const fittedAccounts: Account[] = [];
  const fitted: Commit[] = [];
  // Sized with `more: false`, the longer of the two, so setting it after
  // can only shrink the payload.
  const payload = (): PushPayload => ({
    v: PUSH_PAYLOAD_VERSION,
    commits: fitted,
    more: false,
    ...(uncounted !== undefined ? { uncounted } : {}),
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
  // Both run: a left-out account doesn't stop commits filling the rest.
  const accountsLeftOut = fill(accounts ?? [], fittedAccounts);
  const commitsLeftOut = fill(commits, fitted, PUSH_MAX_COMMITS);
  return { ...payload(), more: accountsLeftOut || commitsLeftOut };
}
