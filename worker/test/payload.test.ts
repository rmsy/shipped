import { describe, expect, it } from "vitest";

import {
  APNS_MAX_BYTES,
  PUSH_MAX_COMMITS,
  PUSH_PAYLOAD_MAX_BYTES,
  UNCOUNTED_MAX_EMAILS,
  pushPayloadSchema,
  utf8Length,
  type Account,
  type Commit,
  type PushPayload,
} from "../src/contract";
import { UNCOUNTED_EMAIL_MAX_LENGTH } from "../src/counting";
import { buildSilentPushPayload } from "../src/apns";
import { mergeRows, type CommitLogRow } from "../src/log";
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

/** A log row of commit `n` for `account`, as `writeCounted` answers it. */
function row(
  n: number,
  account: number,
  over: Partial<CommitLogRow> = {},
): CommitLogRow {
  return {
    account_id: account,
    commit_id: n.toString(16).padStart(12, "0"),
    repo: "octo-shipper/hello-world",
    branch: "main",
    default_branch: "main",
    received_at: T,
    landed_at: T,
    weight: 1,
    squash: 0,
    co_author: 0,
    ...over,
  };
}

/** Checks a payload can be sent: within the contract's limit and Apple's. */
function expectSendable(payload: PushPayload) {
  expect(utf8Length(JSON.stringify(payload))).toBeLessThanOrEqual(
    PUSH_PAYLOAD_MAX_BYTES,
  );
  expect(
    utf8Length(JSON.stringify(buildSilentPushPayload(payload))),
  ).toBeLessThanOrEqual(APNS_MAX_BYTES);
  expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
}

/**
 * A notice whose one email pads a payload of it and `accounts` (when given)
 * to `bytes`.
 */
function noticeFor(bytes: number, accounts?: readonly Account[]) {
  const base = {
    v: 1,
    commits: [],
    more: false,
    uncounted: { account: 5550001, count: 1, emails: [""] },
    ...(accounts !== undefined ? { accounts } : {}),
  };
  const pad = bytes - utf8Length(JSON.stringify(base));
  return { account: 5550001, count: 1, emails: ["e".repeat(pad)] };
}

const OCTO = 5550001;
const MONA = 5550002;
const OCTO_WORK = 5550003;

describe("commitsForDevice", () => {
  // One commit ID in two accounts' rows, from different repos, ordered by
  // received_at as the log answers them. Octo's row is the earlier one.
  const private1 = row(1, OCTO, {
    repo: "octo-shipper/private-plans",
    branch: "secret-launch",
    received_at: T,
    landed_at: null,
  });

  it("merges only the device's accounts' rows: the same commit pushed to another account's repo", () => {
    // Mona co-authored it and pushed it to her fork a minute later.
    const fork = row(1, MONA, {
      repo: "mona-pair/hello-fork",
      branch: "main",
      received_at: T + 60,
      landed_at: T + 60,
      co_author: 1,
    });
    const rows = [private1, fork];

    expect(commitsForDevice(rows, [MONA], [])).toEqual([
      {
        id: "000000000001",
        repo: "mona-pair/hello-fork",
        branch: "main",
        defaultBranch: "main",
        receivedAt: T + 60,
        landedAt: T + 60,
        weight: 1,
        squash: false,
        accounts: [MONA],
        coAuthors: [MONA],
      },
    ]);
    expect(commitsForDevice(rows, [OCTO], [])).toEqual([
      {
        id: "000000000001",
        repo: "octo-shipper/private-plans",
        branch: "secret-launch",
        defaultBranch: "main",
        receivedAt: T,
        weight: 1,
        squash: false,
        accounts: [OCTO],
        coAuthors: [],
      },
    ]);
  });

  it("merges only the device's accounts' rows: another commit whose ID starts the same", () => {
    // Mona's own commit, in her own repo, sharing the 12-character ID of
    // Octo's: none of Octo's repo, branch, times, weight or squash reaches
    // her device, and none of hers reaches his.
    const squashed = { ...private1, weight: 5, squash: 1 };
    const collision = row(1, MONA, {
      repo: "mona-pair/lookalike",
      branch: "trap",
      received_at: T + 3600,
      landed_at: null,
    });
    const rows = [squashed, collision];

    const pushed = [
      { id: "000000000001", message: "Mona's commit", accounts: [MONA] },
    ];
    const [toMona] = commitsForDevice(rows, [MONA], pushed);
    expect(toMona).toEqual({
      id: "000000000001",
      repo: "mona-pair/lookalike",
      branch: "trap",
      defaultBranch: "main",
      receivedAt: T + 3600,
      weight: 1,
      squash: false,
      accounts: [MONA],
      coAuthors: [],
      message: "Mona's commit",
    });
    expect(JSON.stringify(toMona)).not.toMatch(/octo|secret/);

    // Nor her message line, on his own commit.
    const [toOcto] = commitsForDevice(rows, [OCTO], pushed);
    expect(toOcto).not.toHaveProperty("message");
    expect(toOcto).toMatchObject({
      repo: "octo-shipper/private-plans",
      branch: "secret-launch",
      receivedAt: T,
      weight: 5,
      squash: true,
      accounts: [OCTO],
    });
  });

  it("merges every row of a device that hears both accounts, as the log does", () => {
    const fork = row(1, MONA, {
      repo: "mona-pair/hello-fork",
      received_at: T + 60,
      landed_at: T + 60,
    });
    const rows = [private1, fork];
    expect(commitsForDevice(rows, [OCTO, MONA], [])).toEqual(mergeRows(rows));
  });

  it("drops commits with no row of the device's accounts", () => {
    const rows = [row(1, OCTO), row(2, MONA)];
    expect(commitsForDevice(rows, [OCTO], []).map((c) => c.id)).toEqual([
      "000000000001",
    ]);
    expect(commitsForDevice(rows, [OCTO_WORK], [])).toEqual([]);
  });

  it("sends a commit seen under two of one user's accounts once", () => {
    const out = commitsForDevice(
      [row(1, OCTO), row(1, OCTO_WORK, { co_author: 1 })],
      [OCTO, OCTO_WORK],
      [],
    );
    expect(out).toHaveLength(1);
    expect(out[0]).toMatchObject({
      accounts: [OCTO, OCTO_WORK],
      coAuthors: [OCTO_WORK],
    });
  });

  it("puts commits in the push's order with their message lines, and one the push didn't bring last", () => {
    // In the log's order: received_at, then commit ID.
    const rows = [row(1, OCTO), row(2, OCTO), row(3, OCTO)];
    const out = commitsForDevice(
      rows,
      [OCTO],
      [
        { id: "000000000003", message: "Third", accounts: [OCTO] },
        { id: "000000000001", accounts: [OCTO] },
      ],
    );
    expect(out.map((c) => [c.id, c.message])).toEqual([
      ["000000000003", "Third"],
      ["000000000001", undefined],
      ["000000000002", undefined],
    ]);
    expect(out[1]).not.toHaveProperty("message");
  });

  it("builds the same payload, byte for byte, when the device's accounts hold the only rows", () => {
    // A push of two commits for Octo and his work account, the second
    // first logged earlier from a branch, and a squash it completed.
    const rows = [
      row(2, OCTO, { branch: "feature", received_at: T - 600 }),
      row(1, OCTO, { received_at: T }),
      row(1, OCTO_WORK, { received_at: T, co_author: 1 }),
      row(2, OCTO_WORK, { received_at: T, co_author: 1 }),
      row(9, OCTO, { received_at: T, weight: 5, squash: 1 }),
    ];
    const pushed = [
      { id: "000000000001", message: "Ship it", accounts: [OCTO, OCTO_WORK] },
      { id: "000000000002", message: "Land it", accounts: [OCTO, OCTO_WORK] },
    ];
    const payload = buildPushPayload(
      commitsForDevice(rows, [OCTO, OCTO_WORK], pushed),
    );
    expect(JSON.stringify(payload)).toBe(
      `{"v":1,"commits":[` +
        `{"id":"000000000001","repo":"octo-shipper/hello-world","branch":"main","defaultBranch":"main","receivedAt":${T},"landedAt":${T},"weight":1,"squash":false,"accounts":[${OCTO},${OCTO_WORK}],"coAuthors":[${OCTO_WORK}],"message":"Ship it"},` +
        `{"id":"000000000002","repo":"octo-shipper/hello-world","branch":"feature","defaultBranch":"main","receivedAt":${T - 600},"landedAt":${T},"weight":1,"squash":false,"accounts":[${OCTO},${OCTO_WORK}],"coAuthors":[${OCTO_WORK}],"message":"Land it"},` +
        `{"id":"000000000009","repo":"octo-shipper/hello-world","branch":"main","defaultBranch":"main","receivedAt":${T},"landedAt":${T},"weight":5,"squash":true,"accounts":[${OCTO}],"coAuthors":[]}` +
        `],"more":false}`,
    );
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
    expectSendable(payload);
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

  it("sends every account when the whole payload is exactly at the limit", () => {
    const uncounted = noticeFor(PUSH_PAYLOAD_MAX_BYTES, accounts);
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
    const uncounted = noticeFor(PUSH_PAYLOAD_MAX_BYTES + 1, accounts);
    const payload = buildPushPayload([], uncounted, accounts);
    expect(payload.accounts).toEqual(accounts.slice(0, -1));
    expect(payload.more).toBe(true);
    expectSendable(payload);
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

describe("buildPushPayload with a notice too big to send whole", () => {
  /** An address of the most characters counting.ts lets through, all `c`. */
  const longest = (c: string) =>
    c.repeat((UNCOUNTED_EMAIL_MAX_LENGTH - 4) / c.length) + "@a.b";
  const notice = (emails: string[]) => ({ account: 5550001, count: 7, emails });

  it("leaves emails out from the end, without saying to catch up: the log has none", () => {
    // Control characters: 6 bytes each once they are JSON.
    const emails = ["\u0001", "\u0002", "\u0003"].map(longest);
    const payload = buildPushPayload([commit(1)], notice(emails));
    expect(payload).toEqual({
      v: 1,
      commits: [commit(1)],
      more: false,
      uncounted: notice(emails.slice(0, 2)),
    });
    expectSendable(payload);
  });

  it.each([
    ["control characters", "\u0001"],
    ["lone surrogates", "\ud800"],
    ["three-byte characters", "\u20ac"],
    ["four-byte characters", "\u{1f6a2}"],
    ["quotes", '"'],
    ["plain letters", "e"],
  ])("fits with the most emails at the longest length: %s", (_name, c) => {
    const emails = Array.from({ length: UNCOUNTED_MAX_EMAILS }, () =>
      longest(c),
    );
    expect(emails[0]).toHaveLength(UNCOUNTED_EMAIL_MAX_LENGTH);
    const commits = Array.from({ length: 30 }, (_, i) => commit(i + 1));
    const accounts: Account[] = [
      { id: 5550001, login: "octo-shipper", state: "needsReconnect" },
    ];
    const payload = buildPushPayload(commits, notice(emails), accounts);
    expectSendable(payload);
    expect(payload.uncounted).toMatchObject({ account: 5550001, count: 7 });
    expect(payload.uncounted?.emails.length).toBeGreaterThan(0);
    expect(payload.more).toBe(true);
  });

  it("sends the count alone when not even the first email fits", () => {
    const payload = buildPushPayload(
      [commit(1)],
      notice(["e".repeat(PUSH_PAYLOAD_MAX_BYTES), "a@b"]),
    );
    expect(payload).toEqual({
      v: 1,
      commits: [commit(1)],
      more: false,
      uncounted: notice([]),
    });
    expectSendable(payload);
  });

  it("sends a notice whole at exactly the limit, and trims it a byte over", () => {
    const uncounted = noticeFor(PUSH_PAYLOAD_MAX_BYTES);
    const payload = buildPushPayload([], uncounted);
    expect(payload.uncounted).toEqual(uncounted);
    expect(utf8Length(JSON.stringify(payload))).toBe(PUSH_PAYLOAD_MAX_BYTES);
    expectSendable(payload);

    const over = noticeFor(PUSH_PAYLOAD_MAX_BYTES + 1);
    expect(buildPushPayload([], over).uncounted).toEqual({
      ...over,
      emails: [],
    });
  });
});
