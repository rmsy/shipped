/**
 * The silent push's payload (#91), in the contract's form
 * (contract/README.md, "Push payload"). Pure.
 *
 * One push per device for everything one webhook brought it: the commits
 * that count for the accounts the device hears, and the "commits didn't
 * count" notice when it hears the pusher. A device hears only its own
 * accounts: a commit's `accounts` and `coAuthors` are cut to them, as the
 * log does for the keys a device presents.
 */

import {
  PUSH_MAX_COMMITS,
  PUSH_PAYLOAD_MAX_BYTES,
  PUSH_PAYLOAD_VERSION,
  utf8Length,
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
 * The payload for one device: the notice, then commits in order until the
 * next would take the payload over PUSH_PAYLOAD_MAX_BYTES or past
 * PUSH_MAX_COMMITS. `more` is set when any was left out, so the device
 * catches up from the log, which has every one of them (without its
 * message line).
 */
export function buildPushPayload(
  commits: readonly Commit[],
  uncounted?: UncountedNotice,
): PushPayload {
  const fitted: Commit[] = [];
  // Sized with `more: false`, the longer of the two, so setting it after
  // can only shrink the payload.
  const payload = (): PushPayload => ({
    v: PUSH_PAYLOAD_VERSION,
    commits: fitted,
    more: false,
    ...(uncounted !== undefined ? { uncounted } : {}),
  });
  for (const commit of commits) {
    if (fitted.length === PUSH_MAX_COMMITS) break;
    fitted.push(commit);
    if (utf8Length(JSON.stringify(payload())) > PUSH_PAYLOAD_MAX_BYTES) {
      fitted.pop();
      break;
    }
  }
  return { ...payload(), more: fitted.length < commits.length };
}
