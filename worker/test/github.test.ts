import { afterEach, describe, it, expect } from "vitest";
import { env } from "cloudflare:test";

import { APNS_HOSTS, _resetApnsJwtCache } from "../src/apns";
import {
  PUSH_PAYLOAD_KEY,
  pushPayloadSchema,
  type PushPayload,
} from "../src/contract";
import {
  computeHmacHex,
  deliver,
  handlePullRequest,
  handlePush,
  pullRequestClosedSchema,
  pushEventSchema,
  verifyWebhookSignature,
} from "../src/github";
import { readLog } from "../src/log";
import {
  installP8IntoEnv,
  makeTestP8,
  mockFetch,
  resetDb,
  type FetchMockHandle,
} from "./helpers";
import squashPush from "../../contract/fixtures/github/push/squash-merged-to-main.json";
import branchDeleted from "../../contract/fixtures/github/push/branch-deleted.json";
import squashPr from "../../contract/fixtures/github/pull_request/closed-squash-merged.json";

// Signed as GitHub would sign it: the bytes verified are the bytes signed.
const pushRaw = JSON.stringify(squashPush);

describe("verifyWebhookSignature", () => {
  const secret = "super-secret";

  it("accepts a valid sha256= signature", async () => {
    const mac = await computeHmacHex(pushRaw, secret);
    const ok = await verifyWebhookSignature(pushRaw, `sha256=${mac}`, secret);
    expect(ok).toBe(true);
  });

  it("rejects a signature computed with the wrong secret", async () => {
    const mac = await computeHmacHex(pushRaw, "other-secret");
    const ok = await verifyWebhookSignature(pushRaw, `sha256=${mac}`, secret);
    expect(ok).toBe(false);
  });

  it("rejects when the body was tampered", async () => {
    const mac = await computeHmacHex(pushRaw, secret);
    const ok = await verifyWebhookSignature(
      pushRaw.replace("octo-shipper", "evil-shipper"),
      `sha256=${mac}`,
      secret,
    );
    expect(ok).toBe(false);
  });

  it("rejects a missing header", async () => {
    const ok = await verifyWebhookSignature(pushRaw, null, secret);
    expect(ok).toBe(false);
  });

  it("rejects a malformed header prefix", async () => {
    const mac = await computeHmacHex(pushRaw, secret);
    const ok = await verifyWebhookSignature(pushRaw, `md5=${mac}`, secret);
    expect(ok).toBe(false);
  });

  it("rejects non-hex signature bytes", async () => {
    const ok = await verifyWebhookSignature(
      pushRaw,
      "sha256=not-hex!!",
      secret,
    );
    expect(ok).toBe(false);
  });

  it("rejects odd-length hex", async () => {
    const ok = await verifyWebhookSignature(pushRaw, "sha256=abc", secret);
    expect(ok).toBe(false);
  });
});

describe("Zod schemas, on GitHub's recorded deliveries", () => {
  it("reads the squash merge's push", () => {
    const parsed = pushEventSchema.parse(squashPush);
    expect(parsed).toMatchObject({
      ref: "refs/heads/main",
      deleted: false,
      installation: { id: 70000002 },
      repository: {
        full_name: "octo-shipper/hello-world",
        default_branch: "main",
      },
      sender: { id: 5550001, login: "octo-shipper", type: "User" },
    });
    expect(parsed.commits).toHaveLength(1);
    expect(parsed.commits[0]).toMatchObject({
      id: "f77695ae7ad3ec2fa6e918b510913320e4ad7ea5",
      distinct: true,
      author: { email: "octo-shipper@example.com", username: "octo-shipper" },
    });
  });

  it("reads the push that deleted a branch", () => {
    expect(pushEventSchema.parse(branchDeleted)).toMatchObject({
      deleted: true,
      commits: [],
    });
  });

  it("reads the merged pull request", () => {
    expect(pullRequestClosedSchema.parse(squashPr).pull_request).toMatchObject({
      merged: true,
      merge_commit_sha: "f77695ae7ad3ec2fa6e918b510913320e4ad7ea5",
      commits: 5,
      user: { id: 5550001, login: "octo-shipper" },
      base: { ref: "main" },
    });
  });

  it("refuses a push missing what counting reads", () => {
    const { commits: _commits, ...noCommits } = squashPush;
    expect(pushEventSchema.safeParse(noCommits).success).toBe(false);
    const badSha = {
      ...squashPush,
      commits: [{ ...squashPush.commits[0], id: "f77695ae" }],
    };
    expect(pushEventSchema.safeParse(badSha).success).toBe(false);
    const badRepo = {
      ...squashPush,
      repository: { ...squashPush.repository, full_name: "no-slash" },
    };
    expect(pushEventSchema.safeParse(badRepo).success).toBe(false);
  });
});

describe("each device's push, from its own accounts' rows", () => {
  const OCTO = 5550001;
  const MONA = 5550002;
  const INSTALLATION = 70000002;
  const EMAIL_KEY = "an-email-hash-key-for-tests-only-0123456789";
  const T = 1_797_446_912;
  // One 12-character commit ID; the SHAs differ after it in the second case.
  const SHA = "f77695ae7ad3ec2fa6e918b510913320e4ad7ea5";
  const LOOKALIKE = "f77695ae7ad3" + "0".repeat(28);

  let handle: FetchMockHandle | null = null;
  afterEach(() => {
    handle?.restore();
    handle = null;
  });

  async function seed(): Promise<{ octoPhone: string; monaPhone: string }> {
    await resetDb();
    _resetApnsJwtCache();
    installP8IntoEnv(await makeTestP8());
    const phones = {
      octoPhone: "d".repeat(63) + "1",
      monaPhone: "d".repeat(63) + "2",
    };
    const statements: D1PreparedStatement[] = [];
    for (const [id, login, token, n] of [
      [OCTO, "octo-shipper", phones.octoPhone, 1],
      [MONA, "mona-pair", phones.monaPhone, 2],
    ] as const) {
      const deviceId = `00000000-0000-4000-8000-00000000000${n}`;
      statements.push(
        env.DB.prepare(
          `INSERT INTO accounts (id, login, state, created_at, updated_at)
           VALUES (?1, ?2, 'active', 1, 1)`,
        ).bind(id, login),
        env.DB.prepare(
          `INSERT INTO account_installations (account_id, installation_id)
           VALUES (?1, ?2)`,
        ).bind(id, INSTALLATION),
        env.DB.prepare(
          `INSERT INTO devices (device_id, push_token, environment, created_at, updated_at)
           VALUES (?1, ?2, 'production', 1, 1)`,
        ).bind(deviceId, token),
        env.DB.prepare(
          `INSERT INTO device_accounts (device_id, account_id) VALUES (?1, ?2)`,
        ).bind(deviceId, id),
      );
    }
    await env.DB.batch(statements);
    return phones;
  }

  /** A push of one commit to `repo`'s `branch`, by `sender`. */
  function push(opts: {
    sha: string;
    repo: string;
    branch: string;
    sender: { id: number; login: string };
    author: string;
    message: string;
  }) {
    const body = structuredClone(squashPush) as Record<string, unknown>;
    body.ref = `refs/heads/${opts.branch}`;
    body.repository = {
      ...(squashPush.repository as object),
      full_name: opts.repo,
    };
    body.sender = { ...(squashPush.sender as object), ...opts.sender };
    body.commits = [
      {
        ...squashPush.commits[0],
        id: opts.sha,
        message: opts.message,
        author: {
          name: opts.author,
          email: `${opts.author}@example.com`,
          username: opts.author,
        },
      },
    ];
    return pushEventSchema.parse(body);
  }

  /** Delivers a push; answers what each device was sent, by push token. */
  async function deliverPush(
    event: ReturnType<typeof push>,
    receivedAt: number,
  ): Promise<Map<string, PushPayload>> {
    handle?.restore();
    handle = mockFetch(() => new Response(null, { status: 200 }));
    const outgoing = await handlePush(env.DB, EMAIL_KEY, event, receivedAt);
    if (outgoing !== null) await deliver(env, "delivery", outgoing);
    return new Map(
      handle.calls
        .filter((c) => c.url.startsWith(APNS_HOSTS.production))
        .map((c) => {
          const body = JSON.parse(c.body ?? "{}") as Record<string, unknown>;
          expect(body.aps).toEqual({ "content-available": 1 });
          return [
            c.url.split("/").at(-1) ?? "",
            pushPayloadSchema.parse(body[PUSH_PAYLOAD_KEY]),
          ];
        }),
    );
  }

  const octoPrivate = () =>
    push({
      sha: SHA,
      repo: "octo-shipper/private-plans",
      branch: "secret-launch",
      sender: { id: OCTO, login: "octo-shipper" },
      author: "octo-shipper",
      message: "Draft the launch",
    });

  it("sends the same commit pushed later to another repo with that repo, not the first", async () => {
    const { octoPhone, monaPhone } = await seed();
    await deliverPush(octoPrivate(), T);

    // Mona, Octo's co-author, pushes the same commit to her fork.
    const sent = await deliverPush(
      push({
        sha: SHA,
        repo: "mona-pair/hello-fork",
        branch: "main",
        sender: { id: MONA, login: "mona-pair" },
        author: "octo-shipper",
        message:
          "Draft the launch\n\nCo-authored-by: Mona <5550002+mona-pair@users.noreply.github.com>",
      }),
      T + 60,
    );

    const toMona = sent.get(monaPhone)?.commits;
    expect(toMona).toEqual([
      {
        id: "f77695ae7ad3",
        repo: "mona-pair/hello-fork",
        branch: "main",
        defaultBranch: "main",
        receivedAt: T + 60,
        landedAt: T + 60,
        weight: 1,
        squash: false,
        accounts: [MONA],
        coAuthors: [MONA],
        message: "Draft the launch",
      },
    ]);
    expect(JSON.stringify(toMona)).not.toMatch(/private|secret/);
    // What Mona's catch-up would read.
    const { message: _m, ...logged } = toMona?.[0] ?? {};
    expect(await readLog(env.DB, { accountIds: [MONA], now: T + 61 })).toEqual([
      logged,
    ]);

    // Octo's phone hears his own row, as it was.
    expect(sent.get(octoPhone)?.commits).toMatchObject([
      {
        repo: "octo-shipper/private-plans",
        branch: "secret-launch",
        receivedAt: T,
        accounts: [OCTO],
        coAuthors: [],
      },
    ]);
  });

  it("sends another commit whose ID starts the same with its own repo, not the first", async () => {
    const { octoPhone, monaPhone } = await seed();
    await deliverPush(octoPrivate(), T);

    // Mona's own commit, in her own repo, with the same 12-character ID.
    const sent = await deliverPush(
      push({
        sha: LOOKALIKE,
        repo: "mona-pair/lookalike",
        branch: "trap",
        sender: { id: MONA, login: "mona-pair" },
        author: "mona-pair",
        message: "Nothing to see",
      }),
      T + 3600,
    );

    const toMona = sent.get(monaPhone)?.commits;
    expect(toMona).toEqual([
      {
        id: "f77695ae7ad3",
        repo: "mona-pair/lookalike",
        branch: "trap",
        defaultBranch: "main",
        receivedAt: T + 3600,
        weight: 1,
        squash: false,
        accounts: [MONA],
        coAuthors: [],
        message: "Nothing to see",
      },
    ]);
    expect(JSON.stringify(sent.get(monaPhone))).not.toMatch(
      /octo|private|secret/,
    );
    // Octo's phone hears his own row again, without Mona's message line.
    expect(sent.get(octoPhone)?.commits).toEqual([
      {
        id: "f77695ae7ad3",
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

  it("gives a squash merge's message line to the pull request's author when someone else pushed it", async () => {
    const { octoPhone, monaPhone } = await seed();
    // Octo's pull request of 5 commits first, then Mona's push of its squash.
    expect(
      await handlePullRequest(env.DB, pullRequestClosedSchema.parse(squashPr)),
    ).toBeNull();
    const sent = await deliverPush(
      push({
        sha: SHA,
        repo: "octo-shipper/hello-world",
        branch: "main",
        sender: { id: MONA, login: "mona-pair" },
        author: "mona-pair",
        message: "Greet the user by name (#12)",
      }),
      T,
    );

    for (const phone of [octoPhone, monaPhone]) {
      expect(sent.get(phone)?.commits).toMatchObject([
        {
          id: "f77695ae7ad3",
          repo: "octo-shipper/hello-world",
          weight: 5,
          squash: true,
          message: "Greet the user by name (#12)",
        },
      ]);
    }
    expect(sent.get(octoPhone)?.commits[0]?.accounts).toEqual([OCTO]);
  });
});
