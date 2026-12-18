import { describe, expect, it } from "vitest";

import {
  APNS_MAX_BYTES,
  PUSH_MAX_COMMITS,
  PUSH_PAYLOAD_MAX_BYTES,
  pushPayloadSchema,
  utf8Length,
  type Account,
  type Commit,
} from "../src/contract";
import { buildSilentPushPayload } from "../src/apns";
import { buildPushPayload, commitsForDevice } from "../src/payload";

const T = 1_797_446_912;

function commit(n: number, over: Partial<Commit> = {}): Commit {
  return {
    id: n.toString(16).padStart(12, "0"),
    repo: "octo-shipper/hello-world",
    branch: "main",
    defaultBranch: "main",
    receivedAt: T,
    landedAt: T,
    weight: 1,
    squash: false,
    accounts: [5550001],
    coAuthors: [],
    message: "Ship the thing",
    ...over,
  };
}

describe("commitsForDevice", () => {
  it("cuts accounts and co-authors to the device's, and drops commits it doesn't hear", () => {
    const commits = [
      commit(1, { accounts: [1, 2, 3], coAuthors: [2, 3] }),
      commit(2, { accounts: [3], coAuthors: [] }),
    ];
    expect(commitsForDevice(commits, [1, 2])).toEqual([
      { ...commits[0], accounts: [1, 2], coAuthors: [2] },
    ]);
  });

  it("sends a commit seen under two of one user's accounts once", () => {
    const out = commitsForDevice(
      [commit(1, { accounts: [1, 2], coAuthors: [2] })],
      [1, 2],
    );
    expect(out).toHaveLength(1);
    expect(out[0]).toMatchObject({ accounts: [1, 2], coAuthors: [2] });
  });
});

describe("buildPushPayload", () => {
  it("carries every commit when they fit", () => {
    const payload = buildPushPayload([commit(1), commit(2)]);
    expect(payload).toEqual({
      v: 1,
      commits: [commit(1), commit(2)],
      more: false,
    });
    expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
  });

  it("keeps a push of 50 commits under 4 KB and says to catch up", () => {
    const message =
      "Make every long message line as long as the contract lets it be, éé".padEnd(
        98,
        "x",
      );
    const commits = Array.from({ length: 50 }, (_, i) =>
      commit(i + 1, {
        branch: "feature/a-rather-long-branch-name",
        message,
        accounts: [5550001, 5550002],
        coAuthors: [5550002],
      }),
    );
    const payload = buildPushPayload(commits, {
      account: 5550001,
      count: 3,
      emails: ["dev@laptop.local", "root@box", "a@b"],
    });
    expect(payload.more).toBe(true);
    expect(payload.commits.length).toBeGreaterThan(0);
    expect(payload.commits.length).toBeLessThan(PUSH_MAX_COMMITS);
    expect(payload.commits).toEqual(commits.slice(0, payload.commits.length));
    expect(utf8Length(JSON.stringify(payload))).toBeLessThanOrEqual(
      PUSH_PAYLOAD_MAX_BYTES,
    );
    expect(
      utf8Length(JSON.stringify(buildSilentPushPayload(payload))),
    ).toBeLessThanOrEqual(APNS_MAX_BYTES);
    expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
  });

  it("stops at 20 commits however small", () => {
    const commits = Array.from({ length: 25 }, (_, i) => {
      const { message: _message, ...rest } = commit(i + 1, {
        repo: "o/r",
        branch: "m",
        defaultBranch: "m",
      });
      return rest;
    });
    const payload = buildPushPayload(commits);
    expect(payload.commits).toHaveLength(PUSH_MAX_COMMITS);
    expect(payload.more).toBe(true);
    expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
  });

  it("sends only the notice when nothing counted", () => {
    const uncounted = {
      account: 5550001,
      count: 2,
      emails: ["dev@laptop.local"],
    };
    expect(buildPushPayload([], uncounted)).toEqual({
      v: 1,
      commits: [],
      more: false,
      uncounted,
    });
  });

  it("says to catch up when not even one commit fits", () => {
    const payload = buildPushPayload([commit(1, { branch: "b".repeat(4000) })]);
    expect(payload).toEqual({ v: 1, commits: [], more: true });
  });

  it("leaves accounts out unless given, and sends them even empty", () => {
    expect(buildPushPayload([commit(1)])).not.toHaveProperty("accounts");
    expect(buildPushPayload([], undefined, [])).toEqual({
      v: 1,
      commits: [],
      more: false,
      accounts: [],
    });
  });
});

describe("buildPushPayload with accounts", () => {
  /** An account whose JSON is the same length for every `i` below 100. */
  function account(i: number): Account {
    return {
      id: 2_000_000_000 + i,
      login: `login-${String(i).padStart(2, "0")}`.padEnd(39, "x"),
      state: "needsReconnect",
    };
  }
  const accounts = Array.from({ length: 10 }, (_, i) => account(i));

  /** A notice whose one email pads the payload to `bytes` with `accounts`. */
  function noticeFor(bytes: number) {
    const base = {
      v: 1,
      commits: [],
      more: false,
      uncounted: { account: 5550001, count: 1, emails: [""] },
      accounts,
    };
    const pad = bytes - utf8Length(JSON.stringify(base));
    return { account: 5550001, count: 1, emails: ["e".repeat(pad)] };
  }

  it("sends every account when the whole payload is exactly at the limit", () => {
    const uncounted = noticeFor(PUSH_PAYLOAD_MAX_BYTES);
    const payload = buildPushPayload([], uncounted, accounts);
    expect(payload).toEqual({
      v: 1,
      commits: [],
      more: false,
      uncounted,
      accounts,
    });
    expect(utf8Length(JSON.stringify(payload))).toBe(PUSH_PAYLOAD_MAX_BYTES);
    expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
  });

  it("leaves out the last account a byte over the limit and says to catch up", () => {
    const uncounted = noticeFor(PUSH_PAYLOAD_MAX_BYTES + 1);
    const payload = buildPushPayload([], uncounted, accounts);
    expect(payload.accounts).toEqual(accounts.slice(0, -1));
    expect(payload.more).toBe(true);
    expect(utf8Length(JSON.stringify(payload))).toBeLessThanOrEqual(
      PUSH_PAYLOAD_MAX_BYTES,
    );
    expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
  });

  it("fits commits around the accounts, measuring them together", () => {
    const commits = Array.from({ length: PUSH_MAX_COMMITS }, (_, i) =>
      commit(i + 1, { message: "m".repeat(100) }),
    );
    const without = buildPushPayload(commits);
    const withAccounts = buildPushPayload(commits, undefined, accounts);
    expect(withAccounts.accounts).toEqual(accounts);
    expect(withAccounts.commits.length).toBeGreaterThan(0);
    expect(withAccounts.commits.length).toBeLessThan(without.commits.length);
    expect(withAccounts.commits).toEqual(
      commits.slice(0, withAccounts.commits.length),
    );
    expect(withAccounts.more).toBe(true);
    expect(utf8Length(JSON.stringify(withAccounts))).toBeLessThanOrEqual(
      PUSH_PAYLOAD_MAX_BYTES,
    );
    // One more commit would not have fitted.
    const oneMore = {
      ...withAccounts,
      more: false,
      commits: commits.slice(0, withAccounts.commits.length + 1),
    };
    expect(utf8Length(JSON.stringify(oneMore))).toBeGreaterThan(
      PUSH_PAYLOAD_MAX_BYTES,
    );
  });

  it("encodes accounts after the notice, in the contract's key order", () => {
    const uncounted = { account: 5550001, count: 1, emails: ["a@b"] };
    expect(
      JSON.stringify(buildPushPayload([], uncounted, accounts.slice(0, 1))),
    ).toBe(
      JSON.stringify({
        v: 1,
        commits: [],
        more: false,
        uncounted,
        accounts: accounts.slice(0, 1),
      }),
    );
  });
});
