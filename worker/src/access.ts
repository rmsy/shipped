/**
 * Lost access (#92): what the webhook does when GitHub says an account can
 * no longer read what Shipped sends it.
 *
 * | Delivery                                     | What changes                                                     |
 * | -------------------------------------------- | ---------------------------------------------------------------- |
 * | `github_app_authorization` `revoked`         | The account is marked `needsReconnect`                           |
 * | `installation` `deleted` or `suspend`        | Every account loses the installation                             |
 * | `organization` `member_removed`              | The member loses the org's installation                          |
 * | `member` `removed`                           | The collaborator loses the repo owner's installation             |
 * | `installation_repositories`, anything else   | Nothing: GitHub stops sending pushes from repos it took away     |
 *
 * An account that loses its last installation is marked `needsReconnect`
 * too. Each account whose state changed is sent, in the contract's push
 * payload (`accounts`), to the devices linked to it. Losing an installation
 * is enough to stop its commits reaching the account: counting only looks
 * at accounts whose installations include the push's (`directoryFor` in
 * github.ts), co-authors included.
 *
 * Connecting or refreshing the account (accounts.ts) clears the mark and
 * puts back the installations GitHub still lists for it.
 */

import { z } from "zod";

import { buildSilentPushPayload, pushToDevice } from "./apns";
import {
  PUSH_PAYLOAD_VERSION,
  githubUserId,
  type Account,
  type PushPayload,
} from "./contract";
import { devicesForAccounts } from "./devices";
import type { Env } from "./env";

/** The `X-GitHub-Event`s this module reads. */
export const ACCESS_EVENTS: ReadonlySet<string> = new Set([
  "github_app_authorization",
  "installation",
  "installation_repositories",
  "member",
  "organization",
]);

// ---------------------------------------------------------------------------
// Bodies
// ---------------------------------------------------------------------------

const action = z.object({ action: z.string() });
const installation = z.object({ id: z.number().int().positive() });
const user = z.object({ id: githubUserId });

/** `github_app_authorization` `revoked`: only the user, as `sender`. */
const revokedSchema = z.object({ sender: user });

/** `installation` `deleted` or `suspend`. */
const installationSchema = z.object({ installation });

/** `organization` `member_removed`: GitHub's schema lets `user` be null. */
const memberRemovedSchema = z.object({
  installation,
  membership: z.object({ user: user.nullable() }),
});

/** `member` `removed`: the collaborator, who can also be null. */
const memberSchema = z.object({ installation, member: user.nullable() });

/** What one delivery changed: the accounts to tell their devices about. */
export type AccessResult =
  | { readonly ok: true; readonly changed: readonly Account[] }
  | { readonly ok: false };

/**
 * Applies one access delivery to the database and answers the accounts
 * whose state changed. `ok: false` is a body that doesn't match its event
 * and action.
 */
export async function handleAccess(
  db: D1Database,
  event: string,
  body: unknown,
  now: number,
): Promise<AccessResult> {
  const head = action.safeParse(body);
  if (!head.success) return { ok: false };
  const read = <T>(schema: z.ZodType<T>) => schema.safeParse(body);

  switch (`${event}.${head.data.action}`) {
    case "github_app_authorization.revoked": {
      const parsed = read(revokedSchema);
      if (!parsed.success) return { ok: false };
      return {
        ok: true,
        changed: await markRevoked(db, parsed.data.sender.id, now),
      };
    }
    case "installation.deleted":
    case "installation.suspend": {
      const parsed = read(installationSchema);
      if (!parsed.success) return { ok: false };
      return {
        ok: true,
        changed: await dropInstallation(
          db,
          parsed.data.installation.id,
          null,
          now,
        ),
      };
    }
    case "organization.member_removed": {
      const parsed = read(memberRemovedSchema);
      if (!parsed.success) return { ok: false };
      const who = parsed.data.membership.user;
      if (who === null) return { ok: true, changed: [] };
      return {
        ok: true,
        changed: await dropInstallation(
          db,
          parsed.data.installation.id,
          who.id,
          now,
        ),
      };
    }
    case "member.removed": {
      const parsed = read(memberSchema);
      if (!parsed.success) return { ok: false };
      const who = parsed.data.member;
      if (who === null) return { ok: true, changed: [] };
      return {
        ok: true,
        changed: await dropInstallation(
          db,
          parsed.data.installation.id,
          who.id,
          now,
        ),
      };
    }
    default:
      // `installation_repositories` `removed` among them: GitHub stops
      // sending pushes from those repos, so nothing here needs to change.
      return { ok: true, changed: [] };
  }
}

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

interface AccountRow {
  id: number;
  login: string;
  state: "active" | "needsReconnect";
}

/** Marks an active account `needsReconnect`, answering it if it changed. */
async function markRevoked(
  db: D1Database,
  accountId: number,
  now: number,
): Promise<Account[]> {
  const { results } = await db
    .prepare(
      `UPDATE accounts SET state = 'needsReconnect', updated_at = ?2
        WHERE id = ?1 AND state = 'active'
       RETURNING id, login, state`,
    )
    .bind(accountId, now)
    .all<AccountRow>();
  return results;
}

/**
 * Removes the installation from one account, or from every account that has
 * it when `accountId` is null, in one transaction. Each active account that
 * had it and has no other is marked `needsReconnect` and answered.
 */
async function dropInstallation(
  db: D1Database,
  installationId: number,
  accountId: number | null,
  now: number,
): Promise<Account[]> {
  // ?3 IS NULL: every account with the installation.
  const losing = `SELECT account_id FROM account_installations
                   WHERE installation_id = ?1
                     AND (?3 IS NULL OR account_id = ?3)`;
  const [marked] = await db.batch<AccountRow>([
    // Marked before the rows go, while they still say who had it.
    db
      .prepare(
        `UPDATE accounts SET state = 'needsReconnect', updated_at = ?2
          WHERE state = 'active'
            AND id IN (${losing})
            AND NOT EXISTS (
              SELECT 1 FROM account_installations o
               WHERE o.account_id = accounts.id AND o.installation_id <> ?1)
         RETURNING id, login, state`,
      )
      .bind(installationId, now, accountId),
    db
      .prepare(
        `DELETE FROM account_installations
          WHERE installation_id = ?1 AND (?2 IS NULL OR account_id = ?2)`,
      )
      .bind(installationId, accountId),
  ]);
  return marked?.results ?? [];
}

// ---------------------------------------------------------------------------
// Telling devices
// ---------------------------------------------------------------------------

/** The most account IDs one `devicesForAccounts` query binds (D1's limit). */
const ACCOUNTS_PER_QUERY = 100;

/**
 * One silent push to each device linked to a changed account, carrying the
 * changed accounts it hears and no commits. A device linked to accounts in
 * two groups of a hundred gets one push per group. Failures are left to the
 * device's next registration, whose answer carries the same state.
 */
export async function tellDevices(
  env: Env,
  deliveryId: string,
  changed: readonly Account[],
): Promise<void> {
  const sends: Promise<unknown>[] = [];
  for (let i = 0; i < changed.length; i += ACCOUNTS_PER_QUERY) {
    const group = changed.slice(i, i + ACCOUNTS_PER_QUERY);
    const devices = await devicesForAccounts(
      env.DB,
      group.map((a) => a.id),
    );
    for (const device of devices) {
      const hears = new Set(device.accountIds);
      const payload = accountsPayload(group.filter((a) => hears.has(a.id)));
      sends.push(pushToDevice(env, device, buildSilentPushPayload(payload)));
    }
  }
  const outcomes = await Promise.allSettled(sends);
  for (const o of outcomes) {
    if (o.status === "rejected") console.error("access: push failed", o.reason);
  }
  console.log(
    `webhook ${deliveryId}: ${changed.length} accounts changed, ` +
      `told ${sends.length} devices`,
  );
}

/**
 * The push payload for accounts whose state changed. A device hears at most
 * LINK_KEYS_MAX (10) accounts of under 100 bytes each, so it fits in the
 * contract's 3,584 bytes with room to spare.
 */
export function accountsPayload(accounts: readonly Account[]): PushPayload {
  return {
    v: PUSH_PAYLOAD_VERSION,
    commits: [],
    more: false,
    accounts: [...accounts],
  };
}
