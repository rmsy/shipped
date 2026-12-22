/**
 * Lost access (#92), end to end through `POST /github/webhook`: each access
 * delivery in contract/fixtures/github/, what it removes, what it marks and
 * which devices are told; then registration and refresh afterwards.
 */

import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import app from "../src/index";
import { accountsPayload } from "../src/access";
import { APNS_HOSTS, _resetApnsJwtCache } from "../src/apns";
import { _resetJwksCacheForTests } from "../src/app-check";
import {
  LINK_KEYS_HEADER,
  LINK_KEYS_MAX,
  PUSH_PAYLOAD_KEY,
  pushPayloadSchema,
  refreshResponseSchema,
  registerResponseSchema,
  type AccountState,
  type PushPayload,
} from "../src/contract";
import type { Env } from "../src/env";
import { hashLinkKey, insertKeyStatement, newLinkKey } from "../src/link-keys";
import {
  appCheckJwksHandler,
  envWithFakeLimiters,
  installP8IntoEnv,
  makeTestP8,
  mockFetch,
  resetDb,
  signWebhook,
  withValidAppCheck,
  type FetchMockHandle,
} from "./helpers";
import revokedFixture from "../../contract/fixtures/github/github_app_authorization/revoked.json";
import installationDeletedFixture from "../../contract/fixtures/github/installation/deleted.json";
import installationCreatedFixture from "../../contract/fixtures/github/installation/created.json";
import reposRemovedFixture from "../../contract/fixtures/github/installation_repositories/removed.json";
import memberRemovedFixture from "../../contract/fixtures/github/member/removed.json";
import orgMemberRemovedFixture from "../../contract/fixtures/github/organization/member_removed.json";
import squashPushFixture from "../../contract/fixtures/github/push/squash-merged-to-main.json";

// --- The fixtures' people and places (contract/fixtures/github/README.md) ----

const OCTO = 5550001;
const REPO_OWNER = 5550002;
const ORG_ADMIN = 5550003;
const DELETED = 70000001; // installation/deleted.json
const PERSONAL = 70000002;
const REPO_OWNER_INSTALL = 70000010; // member/removed.json
const ORG_INSTALL = 70000011; // organization/member_removed.json
const LOGINS: Record<number, string> = {
  [OCTO]: "octo-shipper",
  [REPO_OWNER]: "repo-owner",
  [ORG_ADMIN]: "org-admin",
};

type Json = Record<string, unknown>;
const clone = <T>(v: T): T => JSON.parse(JSON.stringify(v)) as T;

// --- Setup ------------------------------------------------------------------

interface FakeGitHub {
  installations: number[];
}

let handle: FetchMockHandle | null = null;
let github: FakeGitHub = { installations: [PERSONAL] };
let workerEnv: Env = env;

beforeEach(async () => {
  await resetDb();
  _resetApnsJwtCache();
  _resetJwksCacheForTests();
  installP8IntoEnv(await makeTestP8());
  workerEnv = envWithFakeLimiters().env;
  github = { installations: [PERSONAL] };
  handle = mockFetch(
    appCheckJwksHandler((req) => {
      const url = new URL(req.url);
      if (url.hostname !== "api.github.com") {
        return new Response(null, { status: 200 }); // APNs takes it
      }
      switch (url.pathname) {
        case `/applications/${env.GITHUB_CLIENT_ID}/token`:
          return Response.json({ user: { id: OCTO, login: "octo-shipper" } });
        case "/user/installations":
          return Response.json({
            total_count: github.installations.length,
            installations: github.installations.map((id) => ({ id })),
          });
        case "/user/emails":
          return Response.json([]);
        default:
          return new Response("unexpected", { status: 500 });
      }
    }),
  );
});

afterEach(() => {
  handle?.restore();
  handle = null;
});

/** An active account with these installations; answers its link key. */
async function seedAccount(
  id: number,
  installations: number[],
): Promise<string> {
  const key = newLinkKey();
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO accounts (id, login, state, created_at, updated_at)
       VALUES (?1, ?2, 'active', 1, 1)`,
    ).bind(id, LOGINS[id] ?? `user-${id}`),
    insertKeyStatement(env.DB, id, await hashLinkKey(key), 1),
    ...installations.map((i) =>
      env.DB.prepare(
        `INSERT INTO account_installations (account_id, installation_id)
         VALUES (?1, ?2)`,
      ).bind(id, i),
    ),
  ]);
  return key;
}

function deviceId(n: number): string {
  return `00000000-0000-4000-8000-${n.toString().padStart(12, "0")}`;
}

function pushTokenFor(n: number): string {
  return n.toString(16).padStart(64, "d");
}

/** A device hearing `accounts`; answers its push token. */
async function seedDevice(n: number, accounts: number[]): Promise<string> {
  const token = pushTokenFor(n);
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO devices (device_id, push_token, environment, created_at, updated_at)
       VALUES (?1, ?2, 'production', 1, 1)`,
    ).bind(deviceId(n), token),
    ...accounts.map((a) =>
      env.DB.prepare(
        `INSERT INTO device_accounts (device_id, account_id) VALUES (?1, ?2)`,
      ).bind(deviceId(n), a),
    ),
  ]);
  return token;
}

interface Sent {
  readonly token: string;
  readonly payload: PushPayload;
}

/** What each device was sent, as the contract decodes it. */
function sent(): Sent[] {
  return (handle?.calls ?? [])
    .filter((c) => c.url.startsWith(APNS_HOSTS.production))
    .map((c) => {
      const body = JSON.parse(c.body ?? "{}") as Json;
      expect(body.aps).toEqual({ "content-available": 1 });
      return {
        token: c.url.split("/").at(-1) ?? "",
        payload: pushPayloadSchema.parse(body[PUSH_PAYLOAD_KEY]),
      };
    });
}

async function deliver(
  event: string,
  body: unknown,
  opts: { signature?: string } = {},
): Promise<Response> {
  const raw = JSON.stringify(body);
  const waited: Promise<unknown>[] = [];
  const ctx = {
    waitUntil: (p: Promise<unknown>) => waited.push(p),
    passThroughOnException: () => undefined,
    props: {},
  } as unknown as ExecutionContext;
  const res = await app.request(
    "http://worker.test/github/webhook",
    {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-github-event": event,
        "x-github-delivery": crypto.randomUUID(),
        "x-hub-signature-256":
          opts.signature ?? (await signWebhook(raw, env.GITHUB_WEBHOOK_SECRET)),
      },
      body: raw,
    },
    workerEnv,
    ctx,
  );
  await Promise.all(waited);
  return res;
}

async function stateOf(id: number): Promise<AccountState | null> {
  const row = await env.DB.prepare(`SELECT state FROM accounts WHERE id = ?1`)
    .bind(id)
    .first<{ state: AccountState }>();
  return row?.state ?? null;
}

async function installationsOf(id: number): Promise<number[]> {
  const { results } = await env.DB.prepare(
    `SELECT installation_id FROM account_installations
      WHERE account_id = ?1 ORDER BY installation_id`,
  )
    .bind(id)
    .all<{ installation_id: number }>();
  return results.map((r) => r.installation_id);
}

/** The push a device gets when these accounts change to `state`. */
function told(
  token: string,
  ids: number[],
  state: "needsReconnect" | "appNotInstalled",
): Sent {
  return {
    token,
    payload: accountsPayload(
      ids.map((id) => ({ id, login: LOGINS[id] ?? "", state })),
    ),
  };
}

// --- The deliveries ---------------------------------------------------------

describe("github_app_authorization revoked", () => {
  it("marks the account and tells only its devices", async () => {
    await seedAccount(OCTO, [PERSONAL]);
    await seedAccount(REPO_OWNER, [PERSONAL]);
    const phone = await seedDevice(1, [OCTO]);
    const shared = await seedDevice(2, [OCTO, REPO_OWNER]);
    await seedDevice(3, [REPO_OWNER]);

    const res = await deliver("github_app_authorization", revokedFixture);

    expect(res.status).toBe(200);
    expect(await stateOf(OCTO)).toBe("needsReconnect");
    expect(await stateOf(REPO_OWNER)).toBe("active");
    // Revoking the sign-in leaves the installation in place.
    expect(await installationsOf(OCTO)).toEqual([PERSONAL]);
    expect(sent()).toEqual(
      expect.arrayContaining([
        told(phone, [OCTO], "needsReconnect"),
        told(shared, [OCTO], "needsReconnect"),
      ]),
    );
    expect(sent()).toHaveLength(2);
  });

  it("tells no one when the account was already marked or isn't linked", async () => {
    await seedAccount(OCTO, [PERSONAL]);
    await seedDevice(1, [OCTO]);
    await deliver("github_app_authorization", revokedFixture);
    const before = sent().length;

    await deliver("github_app_authorization", revokedFixture);
    const stranger = clone(revokedFixture) as unknown as Json;
    stranger.sender = { ...(stranger.sender as Json), id: 5559999 };
    expect((await deliver("github_app_authorization", stranger)).status).toBe(
      200,
    );

    expect(sent()).toHaveLength(before);
    expect(await stateOf(5559999)).toBeNull();
  });
});

describe("installation deleted or suspended", () => {
  for (const action of ["deleted", "suspend"]) {
    it(`${action}: every account loses it; one left with none is marked and told`, async () => {
      await seedAccount(OCTO, [DELETED]);
      await seedAccount(REPO_OWNER, [DELETED, PERSONAL]);
      await seedAccount(ORG_ADMIN, [ORG_INSTALL]);
      const octoPhone = await seedDevice(1, [OCTO]);
      await seedDevice(2, [REPO_OWNER]);
      await seedDevice(3, [ORG_ADMIN]);

      const body = { ...clone(installationDeletedFixture), action };
      expect((await deliver("installation", body)).status).toBe(200);

      expect(await installationsOf(OCTO)).toEqual([]);
      expect(await stateOf(OCTO)).toBe("needsReconnect");
      expect(await installationsOf(REPO_OWNER)).toEqual([PERSONAL]);
      expect(await stateOf(REPO_OWNER)).toBe("active");
      expect(await installationsOf(ORG_ADMIN)).toEqual([ORG_INSTALL]);
      expect(sent()).toEqual([told(octoPhone, [OCTO], "appNotInstalled")]);
    });
  }

  it("tells the devices of a revoked account that loses its last installation", async () => {
    await seedAccount(OCTO, [DELETED]);
    const phone = await seedDevice(1, [OCTO]);
    await deliver("github_app_authorization", revokedFixture);
    const before = sent().length;

    expect(
      (await deliver("installation", clone(installationDeletedFixture))).status,
    ).toBe(200);

    expect(await installationsOf(OCTO)).toEqual([]);
    expect(await stateOf(OCTO)).toBe("needsReconnect");
    expect(sent().slice(before)).toEqual([
      told(phone, [OCTO], "appNotInstalled"),
    ]);
  });

  it("changes nothing when the App is installed", async () => {
    await seedAccount(OCTO, [PERSONAL]);
    await seedDevice(1, [OCTO]);
    expect(
      (await deliver("installation", installationCreatedFixture)).status,
    ).toBe(200);
    expect(await installationsOf(OCTO)).toEqual([PERSONAL]);
    expect(await stateOf(OCTO)).toBe("active");
    expect(sent()).toEqual([]);
  });
});

describe("installation_repositories removed", () => {
  it("removes nothing and marks nothing", async () => {
    await seedAccount(OCTO, [PERSONAL]);
    await seedDevice(1, [OCTO]);
    expect(
      (await deliver("installation_repositories", reposRemovedFixture)).status,
    ).toBe(200);
    expect(await installationsOf(OCTO)).toEqual([PERSONAL]);
    expect(await stateOf(OCTO)).toBe("active");
    expect(sent()).toEqual([]);
  });
});

describe("leaving an org or a repo", () => {
  it("organization member_removed: the member loses the org's installation only", async () => {
    await seedAccount(OCTO, [PERSONAL, ORG_INSTALL]);
    await seedAccount(ORG_ADMIN, [ORG_INSTALL]);
    await seedDevice(1, [OCTO]);

    expect(
      (await deliver("organization", orgMemberRemovedFixture)).status,
    ).toBe(200);

    expect(await installationsOf(OCTO)).toEqual([PERSONAL]);
    expect(await stateOf(OCTO)).toBe("active");
    expect(await installationsOf(ORG_ADMIN)).toEqual([ORG_INSTALL]);
    expect(sent()).toEqual([]);
  });

  it("member removed: the collaborator loses the owner's installation", async () => {
    await seedAccount(OCTO, [PERSONAL, REPO_OWNER_INSTALL]);
    await seedAccount(REPO_OWNER, [REPO_OWNER_INSTALL]);

    expect((await deliver("member", memberRemovedFixture)).status).toBe(200);

    expect(await installationsOf(OCTO)).toEqual([PERSONAL]);
    expect(await installationsOf(REPO_OWNER)).toEqual([REPO_OWNER_INSTALL]);
  });

  it("marks and tells a member left with no installation", async () => {
    await seedAccount(OCTO, [ORG_INSTALL]);
    const phone = await seedDevice(1, [OCTO]);

    await deliver("organization", orgMemberRemovedFixture);

    expect(await stateOf(OCTO)).toBe("needsReconnect");
    expect(sent()).toEqual([told(phone, [OCTO], "appNotInstalled")]);
  });

  it("after leaving an org, a commit they co-authored there reaches none of their devices", async () => {
    await seedAccount(OCTO, [PERSONAL, ORG_INSTALL]);
    await seedAccount(ORG_ADMIN, [ORG_INSTALL]);
    const octoPhone = await seedDevice(1, [OCTO]);
    const adminPhone = await seedDevice(2, [ORG_ADMIN]);
    await deliver("organization", orgMemberRemovedFixture);

    const push = clone(squashPushFixture) as unknown as Json;
    push.installation = { id: ORG_INSTALL };
    push.repository = {
      ...(push.repository as Json),
      full_name: "octo-org/private-app",
    };
    push.sender = {
      ...(push.sender as Json),
      id: ORG_ADMIN,
      login: "org-admin",
    };
    const [commit] = push.commits as Json[];
    push.commits = [
      {
        ...commit,
        message:
          "Ship the org's thing\n\n" +
          "Co-authored-by: octo-shipper <5550001+octo-shipper@users.noreply.github.com>",
        author: {
          name: "Org Admin",
          email: "5550003+org-admin@users.noreply.github.com",
          username: "org-admin",
        },
      },
    ];
    expect((await deliver("push", push)).status).toBe(200);

    const pushes = sent();
    expect(pushes.map((s) => s.token)).toEqual([adminPhone]);
    expect(pushes[0]?.payload.commits[0]).toMatchObject({
      repo: "octo-org/private-app",
      accounts: [ORG_ADMIN],
      coAuthors: [],
    });
    expect(pushes.some((s) => s.token === octoPhone)).toBe(false);
    const { results } = await env.DB.prepare(
      `SELECT account_id FROM commit_sightings`,
    ).all<{ account_id: number }>();
    expect(results).toEqual([{ account_id: ORG_ADMIN }]);
  });
});

// --- The gate ---------------------------------------------------------------

describe("the gate", () => {
  it("rejects a bad signature with 401 and changes nothing", async () => {
    await seedAccount(OCTO, [DELETED]);
    await seedDevice(1, [OCTO]);
    const res = await deliver("installation", installationDeletedFixture, {
      signature: `sha256=${"0".repeat(64)}`,
    });
    expect(res.status).toBe(401);
    expect(await installationsOf(OCTO)).toEqual([DELETED]);
    expect(await stateOf(OCTO)).toBe("active");
    expect(sent()).toEqual([]);
  });

  it("rejects a signed body that doesn't match its event with 400", async () => {
    await seedAccount(OCTO, [PERSONAL]);
    const res = await deliver("github_app_authorization", {
      action: "revoked",
      sender: { id: "octo" },
    });
    expect(res.status).toBe(400);
    expect(await stateOf(OCTO)).toBe("active");
  });

  it("acknowledges a member event with no member", async () => {
    await seedAccount(OCTO, [REPO_OWNER_INSTALL]);
    const body = { ...clone(memberRemovedFixture), member: null };
    expect((await deliver("member", body)).status).toBe(200);
    expect(await installationsOf(OCTO)).toEqual([REPO_OWNER_INSTALL]);
  });
});

// --- Afterwards -------------------------------------------------------------

describe("after the mark", () => {
  it("a device that missed the push learns it when it registers", async () => {
    const key = await seedAccount(OCTO, [PERSONAL]);
    await deliver("github_app_authorization", revokedFixture);

    const res = await app.request(
      "http://worker.test/device/register",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          deviceId: deviceId(9),
          pushToken: pushTokenFor(9),
          environment: "production",
          linkKeys: [key],
        }),
      }),
      workerEnv,
    );
    expect(res.status).toBe(200);
    expect(registerResponseSchema.parse(await res.json())).toEqual({
      results: [{ status: "refused", code: "needsReconnect" }],
    });
  });

  it("a device that missed an uninstall learns it when it registers", async () => {
    const key = await seedAccount(OCTO, [DELETED]);
    await deliver("installation", installationDeletedFixture);

    const res = await app.request(
      "http://worker.test/device/register",
      await withValidAppCheck({
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          deviceId: deviceId(9),
          pushToken: pushTokenFor(9),
          environment: "production",
          linkKeys: [key],
        }),
      }),
      workerEnv,
    );
    expect(res.status).toBe(200);
    expect(registerResponseSchema.parse(await res.json())).toEqual({
      results: [{ status: "refused", code: "appNotInstalled" }],
    });
  });

  it("reconnecting clears the mark and puts the installation back", async () => {
    const key = await seedAccount(OCTO, [DELETED]);
    await deliver("installation", installationDeletedFixture);
    expect(await stateOf(OCTO)).toBe("needsReconnect");

    github = { installations: [PERSONAL] };
    const res = await app.request(
      `http://worker.test/accounts/${OCTO}/refresh`,
      await withValidAppCheck({
        method: "POST",
        headers: {
          "content-type": "application/json",
          [LINK_KEYS_HEADER]: key,
        },
        body: JSON.stringify({ githubToken: "ghu_reconnect" }),
      }),
      workerEnv,
    );
    expect(res.status).toBe(200);
    expect(refreshResponseSchema.parse(await res.json()).account.state).toBe(
      "active",
    );
    expect(await stateOf(OCTO)).toBe("active");
    expect(await installationsOf(OCTO)).toEqual([PERSONAL]);
  });
});

describe("accountsPayload", () => {
  it("fits the contract with a device's most accounts at the longest logins", () => {
    const accounts = Array.from({ length: LINK_KEYS_MAX }, (_, i) => ({
      id: 2_000_000_000 + i,
      login: "x".repeat(39),
      state: "appNotInstalled" as const,
    }));
    const payload = accountsPayload(accounts);
    expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
    // Byte for byte what #92 sent before buildPushPayload took accounts.
    expect(JSON.stringify(payload)).toBe(
      JSON.stringify({ v: 1, commits: [], more: false, accounts }),
    );
  });
});
