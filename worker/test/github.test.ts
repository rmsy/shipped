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
  type Outgoing,
} from "../src/github";
import { readLog } from "../src/log";
import { commitsForDevice } from "../src/payload";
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
  function deliverPush(
    event: ReturnType<typeof push>,
    receivedAt: number,
  ): Promise<Map<string, PushPayload>> {
    return deliverOutgoing(() =>
      handlePush(env.DB, EMAIL_KEY, event, receivedAt),
    );
  }

  /** Delivers what `produce` answers; answers what each device was sent. */
  async function deliverOutgoing(
    produce: () => Promise<Outgoing | null>,
  ): Promise<Map<string, PushPayload>> {
    handle?.restore();
    handle = mockFetch(() => new Response(null, { status: 200 }));
    const outgoing = await produce();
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

  /** Octo's push of his own commit, always the same one. */
  const octoPush = (
    repo: string,
    branch: string,
    message = "Greet the user by name",
  ) =>
    push({
      sha: SHA,
      repo,
      branch,
      sender: { id: OCTO, login: "octo-shipper" },
      author: "octo-shipper",
      message,
    });

  const octoPrivate = () =>
    octoPush("octo-shipper/private-plans", "secret-launch", "Draft the launch");

  /** Octo's squash merge of his pull request (`squashPr`), pushed by him. */
  const octoSquash = (message = "Greet the user by name (#12)") =>
    octoPush("Octo-Shipper/Hello-World", "main", message);

  /**
   * Another repo's commit whose ID starts as the squash's does, pushed by
   * `pusher` as its author. Alone on its default branch: a squash candidate
   * itself.
   */
  const lookalike = (pusher = { id: MONA, login: "mona-pair" }) =>
    push({
      sha: LOOKALIKE,
      repo: "mona-pair/lookalike",
      branch: "main",
      sender: pusher,
      author: pusher.login,
      message: "Nothing to see",
    });

  /** Octo's pull request, closed as a squash merge. */
  const mergeSquashPr = () =>
    handlePullRequest(env.DB, pullRequestClosedSchema.parse(squashPr));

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

    // Octo's phone hears both of his rows as one commit, in the repo it
    // landed in, since when he first pushed it.
    expect(sent.get(octoPhone)?.commits).toMatchObject([
      {
        repo: "mona-pair/hello-fork",
        branch: "main",
        receivedAt: T,
        landedAt: T + 60,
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
    // Mona's push left Octo's row as it was, so his phone hears nothing
    // of it (#417).
    expect(sent.has(octoPhone)).toBe(false);
    expect([...sent.keys()]).toEqual([monaPhone]);
  });

  it("merges a changed commit from every account the device hears", async () => {
    const { octoPhone, monaPhone } = await seed();
    // Octo's phone also hears Mona.
    await env.DB.prepare(
      `INSERT INTO device_accounts (device_id, account_id)
       VALUES ('00000000-0000-4000-8000-000000000001', ?1)`,
    )
      .bind(MONA)
      .run();
    // Mona pushes the commit first, then Octo pushes it to his own repo:
    // only his row is new.
    await deliverPush(
      push({
        sha: SHA,
        repo: "mona-pair/hello-fork",
        branch: "feature",
        sender: { id: MONA, login: "mona-pair" },
        author: "mona-pair",
        message: "Draft the launch",
      }),
      T,
    );
    const sent = await deliverPush(octoPrivate(), T + 60);

    // As the phone's catch-up reads it: both rows, merged.
    const { message: _m, ...toOcto } = sent.get(octoPhone)?.commits[0] ?? {};
    expect(toOcto).toMatchObject({ receivedAt: T, accounts: [MONA, OCTO] });
    expect(
      await readLog(env.DB, { accountIds: [OCTO, MONA], now: T + 61 }),
    ).toEqual([toOcto]);
    // Mona's phone hears only her row, which Octo's push left as it was.
    expect(sent.has(monaPhone)).toBe(false);
  });

  it("sends nothing for a push delivered again", async () => {
    const { octoPhone } = await seed();
    const first = await deliverPush(octoPrivate(), T);
    expect([...first.keys()]).toEqual([octoPhone]);

    // GitHub redelivers it: the log already holds every row.
    expect(await handlePush(env.DB, EMAIL_KEY, octoPrivate(), T + 60)).toBe(
      null,
    );
    expect((await deliverPush(octoPrivate(), T + 120)).size).toBe(0);
  });

  it("sends a commit again when its push changed the row", async () => {
    const { octoPhone } = await seed();
    await deliverPush(octoPrivate(), T);

    // The same commit lands on the default branch.
    const landed = await deliverPush(
      push({
        sha: SHA,
        repo: "octo-shipper/private-plans",
        branch: "main",
        sender: { id: OCTO, login: "octo-shipper" },
        author: "octo-shipper",
        message: "Draft the launch",
      }),
      T + 60,
    );

    expect(landed.get(octoPhone)?.commits).toMatchObject([
      { branch: "secret-launch", receivedAt: T, landedAt: T + 60 },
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

    // The pull request delivered again raises nothing, so sends nothing.
    expect(
      await handlePullRequest(env.DB, pullRequestClosedSchema.parse(squashPr)),
    ).toBeNull();
  });

  describe("one commit pushed to two repos (#546)", () => {
    const FORK = "octo-shipper/hello-world";
    const UPSTREAM = "hello-org/hello-world";

    /** The log's rows of the commit: repo, branch, arrival, landing. */
    async function sightings() {
      const { results } = await env.DB.prepare(
        `SELECT repo, branch, received_at, landed_at FROM commit_sightings
          ORDER BY received_at`,
      ).all<{
        repo: string;
        branch: string;
        received_at: number;
        landed_at: number | null;
      }>();
      return results.map((r) => [r.repo, r.branch, r.received_at, r.landed_at]);
    }

    const DAY = 86400;

    it("pushed to a fork, then landed upstream: a row for each, sent once as the upstream's", async () => {
      const { octoPhone } = await seed();
      await deliverPush(octoPush(FORK, "feat"), T);
      const sent = await deliverPush(octoPush(UPSTREAM, "main"), T + 2 * DAY);

      expect(await sightings()).toEqual([
        [FORK, "feat", T, null],
        [UPSTREAM, "main", T + 2 * DAY, T + 2 * DAY],
      ]);
      // One entry, with the day it was first pushed: a phone that counts
      // both repos counts it once, on one day, under either branch rule.
      const entry = {
        id: "f77695ae7ad3",
        repo: UPSTREAM,
        branch: "main",
        defaultBranch: "main",
        receivedAt: T,
        landedAt: T + 2 * DAY,
        weight: 1,
        squash: false,
        accounts: [OCTO],
        coAuthors: [],
      };
      expect(sent.get(octoPhone)?.commits).toEqual([
        { ...entry, message: "Greet the user by name" },
      ]);
      const now = T + 2 * DAY + 60;
      expect(await readLog(env.DB, { accountIds: [OCTO], now })).toEqual([
        entry,
      ]);
      // A catch-up since the day between, when only the upstream's row was
      // written, says the same.
      await env.DB.prepare(
        `UPDATE commit_sightings SET written_at = received_at`,
      ).run();
      expect(
        await readLog(env.DB, { accountIds: [OCTO], since: T + DAY, now }),
      ).toEqual([entry]);
    });

    it("landed upstream, then the fork synced: its row lands, and nothing new to send", async () => {
      await seed();
      await deliverPush(octoPush(FORK, "feat"), T);
      await deliverPush(octoPush(UPSTREAM, "main"), T + DAY);
      const synced = await deliverPush(octoPush(FORK, "main"), T + 2 * DAY);
      expect(await sightings()).toEqual([
        [FORK, "feat", T, T + 2 * DAY],
        [UPSTREAM, "main", T + DAY, T + DAY],
      ]);
      expect(synced.size).toBe(0);
    });

    it("landed upstream, then pushed to a fork: a row there, and nothing new to send", async () => {
      await seed();
      await deliverPush(octoPush(UPSTREAM, "main"), T);
      const before = await readLog(env.DB, { accountIds: [OCTO], now: T });
      const sent = await deliverPush(octoPush(FORK, "feat"), T + 60);

      expect(await sightings()).toEqual([
        [UPSTREAM, "main", T, T],
        [FORK, "feat", T + 60, null],
      ]);
      expect(before).toMatchObject([
        { repo: UPSTREAM, receivedAt: T, landedAt: T },
      ]);
      expect(
        await readLog(env.DB, { accountIds: [OCTO], now: T + 60 }),
      ).toEqual(before);
      expect(sent.size).toBe(0);
    });

    it("landing on one repo's default branch leaves the other's row unlanded, and each lands on its own", async () => {
      await seed();
      await deliverPush(octoPush(UPSTREAM, "feat"), T);
      await deliverPush(octoPush("octo-shipper/scratch", "main"), T + 60);
      expect(await sightings()).toEqual([
        [UPSTREAM, "feat", T, null],
        ["octo-shipper/scratch", "main", T + 60, T + 60],
      ]);

      // The name in another case is the same repo.
      await deliverPush(octoPush("Hello-Org/Hello-World", "main"), T + 120);
      expect(await sightings()).toEqual([
        [UPSTREAM, "feat", T, T + 120],
        ["octo-shipper/scratch", "main", T + 60, T + 60],
      ]);
    });

    it("sends a pull request's raise with the commit's first arrival in another repo", async () => {
      const { octoPhone } = await seed();
      await deliverPush(octoPush("hello-org/mirror", "feat"), T);
      await deliverPush(octoSquash(), T + DAY);
      const sent = await deliverOutgoing(mergeSquashPr);
      expect(sent.get(octoPhone)?.commits).toMatchObject([
        {
          repo: "Octo-Shipper/Hello-World",
          receivedAt: T,
          landedAt: T + DAY,
          weight: 5,
          squash: true,
        },
      ]);
    });
  });

  describe("a squash merge beside another repo's commit with the same ID (#416)", () => {
    type Step = "lookalike" | "pullRequest" | "squash";
    const ORDERS: Step[][] = [
      ["lookalike", "pullRequest", "squash"],
      ["lookalike", "squash", "pullRequest"],
      ["pullRequest", "lookalike", "squash"],
      ["squash", "lookalike", "pullRequest"],
      ["pullRequest", "squash", "lookalike"],
      ["squash", "pullRequest", "lookalike"],
    ];

    /** Every row of the commit ID, pending ones too, by account. */
    async function rowsOfId() {
      const { results } = await env.DB.prepare(
        `SELECT account_id, repo, branch, received_at, landed_at, weight,
                squash, co_author
           FROM commit_sightings WHERE commit_id = 'f77695ae7ad3'
          ORDER BY account_id, repo`,
      ).all();
      return results;
    }

    /**
     * Runs the steps a minute apart, the lookalike pushed by `pusher` as its
     * author. Answers each step's time and what it sent.
     */
    async function run(
      order: readonly Step[],
      pusher: { id: number; login: string },
      squashMessage = "Greet the user by name (#12)",
    ) {
      const at = (step: Step) => T + 60 * order.indexOf(step);
      const sent: Partial<Record<Step, Map<string, PushPayload>>> = {};
      for (const step of order) {
        sent[step] = await (step === "pullRequest"
          ? deliverOutgoing(mergeSquashPr)
          : deliverPush(
              step === "squash" ? octoSquash(squashMessage) : lookalike(pusher),
              at(step),
            ));
      }
      return { at, sent };
    }

    it.each(ORDERS)(
      "credits Octo's squash and leaves Mona's row as it was: %s, %s, %s",
      async (...order) => {
        const { octoPhone, monaPhone } = await seed();
        const { at, sent } = await run(order, {
          id: MONA,
          login: "mona-pair",
        });

        expect(await rowsOfId()).toEqual([
          {
            account_id: OCTO,
            repo: "Octo-Shipper/Hello-World",
            branch: "main",
            received_at: at("squash"),
            landed_at: at("squash"),
            weight: 5,
            squash: 1,
            co_author: 0,
          },
          {
            account_id: MONA,
            repo: "mona-pair/lookalike",
            branch: "main",
            received_at: at("lookalike"),
            landed_at: at("lookalike"),
            weight: 1,
            squash: 0,
            co_author: 0,
          },
        ]);

        // What each catch-up reads.
        expect(
          await readLog(env.DB, { accountIds: [OCTO], now: T + 600 }),
        ).toMatchObject([
          { repo: "Octo-Shipper/Hello-World", weight: 5, squash: true },
        ]);
        expect(
          await readLog(env.DB, { accountIds: [MONA], now: T + 600 }),
        ).toMatchObject([
          { repo: "mona-pair/lookalike", weight: 1, squash: false },
        ]);

        // The last of Octo's two deliveries sends him the squash.
        const octoLast =
          at("pullRequest") > at("squash") ? "pullRequest" : "squash";
        expect(sent[octoLast]?.get(octoPhone)?.commits).toMatchObject([
          { repo: "Octo-Shipper/Hello-World", weight: 5, squash: true },
        ]);
        // Only the lookalike's push reaches Mona's phone, and only it; the
        // squash's deliveries leave her row as it was, so send her nothing
        // (#417).
        expect([...(sent.lookalike?.keys() ?? [])]).toEqual([monaPhone]);
        expect(sent.pullRequest?.has(monaPhone)).toBe(false);
        expect(sent.squash?.has(monaPhone)).toBe(false);
        for (const delivery of Object.values(sent)) {
          for (const c of delivery.get(monaPhone)?.commits ?? []) {
            expect(c).toMatchObject({
              repo: "mona-pair/lookalike",
              weight: 1,
              squash: false,
            });
          }
        }
      },
    );

    it.each(ORDERS)(
      "leaves the author's own row in another repo as it was: %s, %s, %s",
      async (...order) => {
        await seed();
        // Mona co-authored the squash.
        const { at } = await run(
          order,
          { id: OCTO, login: "octo-shipper" },
          "Greet the user by name (#12)\n\nCo-authored-by: Mona <5550002+mona-pair@users.noreply.github.com>",
        );

        const squashRow = {
          repo: "Octo-Shipper/Hello-World",
          received_at: at("squash"),
          weight: 5,
          squash: 1,
        };
        // Octo has a row in each repo, so the pull request credits him in
        // its own whatever came first.
        expect(await rowsOfId()).toMatchObject([
          {
            account_id: OCTO,
            repo: "mona-pair/lookalike",
            received_at: at("lookalike"),
            weight: 1,
            squash: 0,
          },
          { account_id: OCTO, ...squashRow },
          { account_id: MONA, ...squashRow },
        ]);
      },
    );
  });

  describe("a squash push in the same second as another repo's commit with the same ID (#427)", () => {
    /**
     * Handles a push, then checks that it brought the commit for `account`
     * alone and that `other`'s phone gets no message line from it, from
     * the push as it is (sends nothing) or from `commitsForDevice` itself.
     */
    async function expectOnlyOwnLine(
      event: ReturnType<typeof push>,
      account: number,
      other: { account: number; phone: string },
    ) {
      const outgoing = await handlePush(env.DB, EMAIL_KEY, event, T);
      expect(outgoing?.pushed).toEqual([
        expect.objectContaining({ id: "f77695ae7ad3", accounts: [account] }),
      ]);
      const toOther = commitsForDevice(
        outgoing?.rows ?? [],
        [other.account],
        outgoing?.pushed ?? [],
      );
      expect(toOther).toHaveLength(1);
      expect(toOther[0]?.message).toBeUndefined();

      const sent = await deliverOutgoing(() => Promise.resolve(outgoing));
      expect(sent.has(other.phone)).toBe(false);
      return sent;
    }

    it("keeps Octo's squash message line off Mona's same-second lookalike", async () => {
      const { octoPhone, monaPhone } = await seed();
      await deliverPush(lookalike(), T);
      expect(await mergeSquashPr()).toBeNull();

      const sent = await expectOnlyOwnLine(octoSquash(), OCTO, {
        account: MONA,
        phone: monaPhone,
      });
      expect(sent.get(octoPhone)?.commits).toMatchObject([
        {
          repo: "Octo-Shipper/Hello-World",
          weight: 5,
          squash: true,
          message: "Greet the user by name (#12)",
        },
      ]);
    });

    it("keeps Mona's message line off Octo's same-second squash", async () => {
      const { octoPhone, monaPhone } = await seed();
      expect(await mergeSquashPr()).toBeNull();
      await deliverPush(octoSquash(), T);

      const sent = await expectOnlyOwnLine(lookalike(), MONA, {
        account: OCTO,
        phone: octoPhone,
      });
      expect(sent.get(monaPhone)?.commits).toMatchObject([
        { repo: "mona-pair/lookalike", weight: 1, message: "Nothing to see" },
      ]);
    });
  });
});
