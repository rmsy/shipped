import { describe, expect, it } from "vitest";

import {
  branchOf,
  coAuthorEmails,
  countPush,
  isBotPush,
  isMergeQueueLanding,
  noreplyOwner,
  pushEmails,
  type Directory,
  type PushCommitInput,
  type PushInput,
} from "../src/counting";
import squashPush from "../../contract/fixtures/github/push/squash-merged-to-main.json";

const [squashCommit] = squashPush.commits;
if (squashCommit === undefined) throw new Error("fixture has no commit");

// The fixtures' people (contract/fixtures/github/README.md).
const OCTO = { id: 5550001, login: "octo-shipper" };
const MONA = { id: 5550002, login: "mona-pair" };
const OTHER = { id: 5550003, login: "someone-else" };
const T = 1_797_446_912;

const sha = (n: number) => n.toString(16).padStart(12, "0").padEnd(40, "a");

function commit(over: Partial<PushCommitInput> = {}): PushCommitInput {
  return {
    id: sha(1),
    distinct: true,
    message: "Ship it",
    author: { email: "octo-shipper@example.com", username: OCTO.login },
    ...over,
  };
}

function push(over: Partial<PushInput> = {}): PushInput {
  return {
    ref: "refs/heads/main",
    deleted: false,
    repo: "octo-shipper/hello-world",
    defaultBranch: "main",
    sender: { id: OCTO.id, login: OCTO.login, type: "User" },
    commits: [commit()],
    ...over,
  };
}

function directory(
  emails: Record<string, number[]> = {},
  candidates = [OCTO, MONA],
): Directory {
  return { candidates, emailAccounts: new Map(Object.entries(emails)) };
}

describe("branchOf", () => {
  it("names a branch and nothing else", () => {
    expect(branchOf("refs/heads/main")).toBe("main");
    expect(branchOf("refs/heads/feature/a")).toBe("feature/a");
    expect(branchOf("refs/tags/v1.0")).toBeNull();
    expect(branchOf("refs/heads/")).toBeNull();
  });
});

describe("noreplyOwner", () => {
  it("reads the ID from an ID+login address", () => {
    expect(noreplyOwner("5550002+mona-pair@users.noreply.github.com")).toEqual({
      id: 5550002,
    });
    expect(noreplyOwner(" 5550002+Mona@Users.NoReply.GitHub.com ")).toEqual({
      id: 5550002,
    });
  });

  it("reads only the username from the older form", () => {
    expect(noreplyOwner("mona-pair@users.noreply.github.com")).toEqual({
      login: "mona-pair",
    });
  });

  it("is null for any other address", () => {
    expect(noreplyOwner("mona@example.com")).toBeNull();
    expect(noreplyOwner("@users.noreply.github.com")).toBeNull();
    expect(noreplyOwner("0+x@users.noreply.github.com")).toBeNull();
  });
});

describe("coAuthorEmails", () => {
  it("finds every line, in any case, anywhere in the message", () => {
    expect(coAuthorEmails(squashCommit.message)).toEqual(
      Array(6).fill("mona-pair@example.com"),
    );
    expect(
      coAuthorEmails(
        "Fix\n\nco-authored-by: A <a@x.io>\r\nCO-AUTHORED-BY:B<b@x.io>",
      ),
    ).toEqual(["a@x.io", "b@x.io"]);
  });

  it("ignores lines that aren't trailers", () => {
    expect(
      coAuthorEmails(
        "Say Co-authored-by: A <a@x.io> mid-line\nCo-authored-by: no address",
      ),
    ).toEqual([]);
  });
});

describe("pushEmails", () => {
  it("lists author and co-author addresses once, normalized, without no-reply ones", () => {
    const emails = pushEmails(
      push({
        commits: [
          commit({
            author: { email: "Octo@Example.com" },
            message:
              "x\n\nCo-authored-by: M <5550002+mona@users.noreply.github.com>\nCo-authored-by: M <mona@example.com>",
          }),
          commit({ author: { email: "octo@example.com " } }),
        ],
      }),
    );
    expect(emails).toEqual(["octo@example.com", "mona@example.com"]);
  });
});

describe("isBotPush", () => {
  it("knows a bot by its type or its name", () => {
    expect(isBotPush({ sender: { id: 1, login: "renovate[bot]" } })).toBe(true);
    expect(isBotPush({ sender: { id: 1, login: "x", type: "Bot" } })).toBe(
      true,
    );
    expect(isBotPush({ sender: { id: 1, login: "octo", type: "User" } })).toBe(
      false,
    );
  });
});

describe("isMergeQueueLanding", () => {
  const queue = { id: 9, login: "github-merge-queue[bot]", type: "Bot" };
  it("is the merge queue's push to the default branch only", () => {
    expect(isMergeQueueLanding(push({ sender: queue }))).toBe(true);
    expect(
      isMergeQueueLanding(
        push({
          sender: queue,
          ref: "refs/heads/gh-readonly-queue/main/pr-12-abc",
        }),
      ),
    ).toBe(false);
    expect(isMergeQueueLanding(push())).toBe(false);
    expect(
      isMergeQueueLanding(
        push({ sender: { id: 9, login: "dependabot[bot]", type: "Bot" } }),
      ),
    ).toBe(false);
  });
});

describe("countPush", () => {
  it("counts a commit for its author, the pusher, by GitHub's ID", () => {
    const out = countPush(push(), directory(), T);
    expect(out.commits).toEqual([
      {
        id: sha(1).slice(0, 12),
        repo: "octo-shipper/hello-world",
        branch: "main",
        defaultBranch: "main",
        receivedAt: T,
        landedAt: T,
        accounts: [OCTO.id],
        coAuthors: [],
        message: "Ship it",
      },
    ]);
    expect(out.uncounted).toBeUndefined();
  });

  it("matches a renamed account by its ID, not its old username", () => {
    // The account connected as "octo-old" and was renamed since.
    const renamed = { id: OCTO.id, login: "octo-old" };
    const out = countPush(push(), directory({}, [renamed, MONA]), T);
    expect(out.commits[0]?.accounts).toEqual([OCTO.id]);
  });

  it("matches an author who isn't the pusher by verified email", () => {
    const out = countPush(
      push({
        commits: [
          commit({
            author: { email: "Mona@Example.com", username: "mona-new-name" },
          }),
        ],
      }),
      directory({ "mona@example.com": [MONA.id] }),
      T,
    );
    expect(out.commits[0]?.accounts).toEqual([MONA.id]);
  });

  it("falls back to the username the account last had", () => {
    const out = countPush(
      push({
        commits: [
          commit({ author: { email: "m@laptop", username: "Mona-Pair" } }),
        ],
      }),
      directory(),
      T,
    );
    expect(out.commits[0]?.accounts).toEqual([MONA.id]);
  });

  it("counts co-authors by no-reply address and by verified email, never the author", () => {
    const message = [
      "Pair on it",
      "",
      "Co-authored-by: Mona <5550002+mona-pair@users.noreply.github.com>",
      "Co-authored-by: Octo <octo-shipper@example.com>",
      "Co-authored-by: Other <other@example.com>",
      "Co-authored-by: Ghost <99999+ghost@users.noreply.github.com>",
    ].join("\n");
    const out = countPush(
      push({ commits: [commit({ message })] }),
      directory(
        {
          "octo-shipper@example.com": [OCTO.id],
          "other@example.com": [OTHER.id],
        },
        [OCTO, MONA, OTHER],
      ),
      T,
    );
    expect(out.commits[0]?.accounts).toEqual([OCTO.id, MONA.id, OTHER.id]);
    expect(out.commits[0]?.coAuthors).toEqual([MONA.id, OTHER.id]);
  });

  it("counts a co-author by verified email in the recorded squash merge", () => {
    const c = squashCommit;
    const out = countPush(
      push({
        commits: [
          {
            ...c,
            author: { email: c.author.email, username: c.author.username },
          },
        ],
      }),
      directory({ "mona-pair@example.com": [MONA.id] }),
      T,
    );
    expect(out.commits[0]).toMatchObject({
      id: "f77695ae7ad3",
      accounts: [OCTO.id, MONA.id],
      coAuthors: [MONA.id],
      message: "Greet the user by name (#12)",
    });
    expect(out.squash?.id).toBe("f77695ae7ad3");
  });

  it("considers only accounts that can hear the repo", () => {
    const out = countPush(
      push({
        commits: [
          commit({
            author: { email: "x@example.com", username: "stranger" },
            message:
              "x\n\nCo-authored-by: O <5550003+someone-else@users.noreply.github.com>",
          }),
        ],
      }),
      directory({ "x@example.com": [OTHER.id] }),
      T,
    );
    expect(out.commits).toEqual([]);
  });

  it("counts a commit on a branch without landedAt", () => {
    const out = countPush(push({ ref: "refs/heads/feature" }), directory(), T);
    expect(out.commits[0]).toMatchObject({
      branch: "feature",
      defaultBranch: "main",
    });
    expect(out.commits[0]).not.toHaveProperty("landedAt");
    expect(out.squash?.id).toBeUndefined();
  });

  it("skips a commit already pushed when it reaches another branch", () => {
    const out = countPush(
      push({ ref: "refs/heads/other", commits: [commit({ distinct: false })] }),
      directory(),
      T,
    );
    expect(out.commits).toEqual([]);
  });

  it("sends a commit already pushed again when it lands on the default branch", () => {
    const out = countPush(
      push({ commits: [commit({ distinct: false })] }),
      directory(),
      T,
    );
    expect(out.commits[0]).toMatchObject({
      branch: "main",
      receivedAt: T,
      landedAt: T,
    });
    expect(out.squash?.id).toBeUndefined();
  });

  it("names a squash candidate only for a push of one new commit to the default branch", () => {
    expect(countPush(push(), directory(), T).squash?.id).toBe(
      sha(1).slice(0, 12),
    );
    expect(
      countPush(
        push({ commits: [commit(), commit({ id: sha(2) })] }),
        directory(),
        T,
      ).squash?.id,
    ).toBeUndefined();
  });

  it("tells the pusher about commits whose author email matches no GitHub account", () => {
    const out = countPush(
      push({
        ref: "refs/heads/wip",
        commits: [
          commit({ id: sha(1), author: { email: "dev@laptop.local" } }),
          commit({ id: sha(2), author: { email: "dev@laptop.local" } }),
          commit({ id: sha(3), author: { email: "root@box" } }),
          commit({ id: sha(4), author: { email: "a@b" } }),
          commit({ id: sha(5), author: { email: "c@d" } }),
          commit({ id: sha(6), author: { email: `${"x".repeat(250)}@long` } }),
          commit({ id: sha(7) }),
          commit({
            id: sha(8),
            distinct: false,
            author: { email: "old@laptop" },
          }),
        ],
      }),
      directory(),
      T,
    );
    expect(out.uncounted).toEqual({
      account: OCTO.id,
      count: 6,
      emails: ["dev@laptop.local", "root@box", "a@b"],
    });
    expect(out.commits.map((c) => c.id)).toEqual([sha(7).slice(0, 12)]);
  });

  it("sends no notice for a commit that counts for the pusher as a co-author", () => {
    const out = countPush(
      push({
        commits: [
          commit({
            author: { email: "octo@work.example" },
            message:
              "x\n\nCo-authored-by: Octo <5550001+octo-shipper@users.noreply.github.com>",
          }),
        ],
      }),
      directory(),
      T,
    );
    expect(out.uncounted).toBeUndefined();
    expect(out.commits[0]).toMatchObject({
      accounts: [OCTO.id],
      coAuthors: [OCTO.id],
    });
  });

  it("reads a null email or username as missing", () => {
    const out = countPush(
      push({
        commits: [
          commit({ id: sha(1), author: { email: null, username: null } }),
          commit({ id: sha(2) }),
        ],
      }),
      directory(),
      T,
    );
    expect(out.commits.map((c) => c.id)).toEqual([sha(2).slice(0, 12)]);
    expect(out.uncounted).toEqual({ account: OCTO.id, count: 1, emails: [] });
  });

  it("sends no notice when the pusher isn't linked", () => {
    const out = countPush(
      push({
        sender: { id: 77, login: "stranger" },
        commits: [commit({ author: { email: "dev@laptop.local" } })],
      }),
      directory(),
      T,
    );
    expect(out).toEqual({
      commits: [],
      squash: {
        id: sha(1).slice(0, 12),
        repo: "octo-shipper/hello-world",
        branch: "main",
        receivedAt: T,
      },
    });
  });

  it("counts the merge queue's landings for the commits' own people", () => {
    const queue = { id: 9, login: "github-merge-queue[bot]", type: "Bot" };
    const landed = countPush(
      push({
        sender: queue,
        commits: [
          commit({
            distinct: false,
            author: {
              email: "5550002+mona-pair@users.noreply.github.com",
              username: "mona-pair",
            },
          }),
        ],
      }),
      directory(),
      T,
    );
    expect(landed.commits).toMatchObject([
      { accounts: [MONA.id], coAuthors: [], receivedAt: T, landedAt: T },
    ]);
    // Already on the queue's branch, but new to the default branch: a squash.
    expect(landed.squash?.id).toBe(sha(1).slice(0, 12));
    expect(landed.squash).not.toHaveProperty("onlyIfPending");
    expect(landed.uncounted).toBeUndefined();

    // The queue's own branches count nothing.
    expect(
      countPush(
        push({
          sender: queue,
          ref: "refs/heads/gh-readonly-queue/main/pr-12-abc",
        }),
        directory(),
        T,
      ),
    ).toEqual({ commits: [] });
  });

  it("counts a bot's one commit on the default branch only if a pull request named it", () => {
    const sender = { id: 9, login: "mergify[bot]", type: "Bot" };
    // Even one the bot staged on a branch of its own first.
    for (const distinct of [true, false]) {
      const out = countPush(
        push({ sender, commits: [commit({ distinct })] }),
        directory(),
        T,
      );
      expect(out.commits).toMatchObject([
        { accounts: [OCTO.id], receivedAt: T, landedAt: T },
      ]);
      expect(out.squash).toEqual({
        id: sha(1).slice(0, 12),
        repo: "octo-shipper/hello-world",
        branch: "main",
        receivedAt: T,
        onlyIfPending: true,
      });
      expect(out.uncounted).toBeUndefined();
    }
  });

  it("counts nothing for bots, deleted branches, tags or empty pushes", () => {
    const none = { commits: [] };
    const sender = { id: 9, login: "dependabot[bot]", type: "Bot" };
    expect(
      countPush(push({ sender, ref: "refs/heads/feature" }), directory(), T),
    ).toEqual(none);
    expect(
      countPush(
        push({ sender, commits: [commit(), commit({ id: sha(2) })] }),
        directory(),
        T,
      ),
    ).toEqual(none);
    expect(
      countPush(push({ deleted: true, commits: [] }), directory(), T),
    ).toEqual(none);
    expect(countPush(push({ ref: "refs/tags/v1" }), directory(), T)).toEqual(
      none,
    );
    expect(countPush(push({ commits: [] }), directory(), T)).toEqual(none);
    expect(countPush(push(), directory({}, []), T)).toEqual(none);
  });

  it("leaves the message out when its first line is blank", () => {
    const out = countPush(
      push({ commits: [commit({ message: "  \nbody" })] }),
      directory(),
      T,
    );
    expect(out.commits[0]).not.toHaveProperty("message");
  });
});
