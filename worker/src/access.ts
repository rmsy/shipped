/**
 * Lost access (#92): what the webhook does when GitHub says an account can
 * no longer read what Shipped sends it. The deliveries and what each one
 * changes are in worker/README.md, "Lost access".
 *
 * An account loses the installation it lost access to. One revoked is marked
 * `needsReconnect`; one left with no installation is marked too, and goes to
 * devices as `appNotInstalled` (see `accountsForKeys` in devices.ts). Its
 * devices are sent its new state in the contract's push payload
 * (`accounts`). Losing an
 * installation is enough to stop its commits reaching the account: counting
 * only looks at accounts whose installations include the push's
 * (`directoryFor` in github.ts), co-authors included. Connecting or
 * refreshing the account (accounts.ts) clears the mark and puts back the
 * installations GitHub still lists for it.
 */

import { z } from "zod";

import { buildSilentPushPayload, pushToDevice } from "./apns";
import { githubUserId, type Account, type PushPayload } from "./contract";
import { wireStateSql, type LinkedDevice } from "./devices";
import type { Env } from "./env";
import { buildPushPayload } from "./payload";

// ---------------------------------------------------------------------------
// Bodies
// ---------------------------------------------------------------------------

/** What a delivery takes away: a sign-in, or an installation. */
type Loss =
  | { readonly revoked: number }
  | { readonly installation: number; readonly account: number | null };

const installation = z.object({ id: z.number().int().positive() });
const user = z.object({ id: githubUserId });

/** An installation lost by one user, who GitHub's schema lets be null. */
const lostBy = (who: { id: number } | null, id: number): Loss | null =>
  who === null ? null : { installation: id, account: who.id };

/** `installation` `deleted` or `suspend`: every account loses it. */
const uninstalled = z
  .object({ installation })
  .transform((b) => ({ installation: b.installation.id, account: null }));

/**
 * The deliveries that take access away, by `event.action`, each read into
 * what it takes away (null: nothing). Unknown keys are ignored.
 */
const LOSSES: Readonly<Record<string, z.ZodType<Loss | null>>> = {
  // Carries only the user, as `sender`.
  "github_app_authorization.revoked": z
    .object({ sender: user })
    .transform((b) => ({ revoked: b.sender.id })),
  "installation.deleted": uninstalled,
  "installation.suspend": uninstalled,
  "organization.member_removed": z
    .object({ installation, membership: z.object({ user: user.nullable() }) })
    .transform((b) => lostBy(b.membership.user, b.installation.id)),
  "member.removed": z
    .object({ installation, member: user.nullable() })
    .transform((b) => lostBy(b.member, b.installation.id)),
};

/** The `X-GitHub-Event`s this module reads. */
export const ACCESS_EVENTS: ReadonlySet<string> = new Set(
  Object.keys(LOSSES).map((key) => key.slice(0, key.indexOf("."))),
);

const actionSchema = z.object({ action: z.string() });

/** What one delivery changed: the accounts to tell their devices about. */
export type AccessResult =
  | { readonly ok: true; readonly changed: readonly Account[] }
  | { readonly ok: false };

/**
 * Applies one access delivery to the database and answers the accounts
 * whose state changed. `ok: false` is a body that doesn't match its event
 * and action; an action that takes nothing away changes nothing.
 */
export async function handleAccess(
  db: D1Database,
  event: string,
  body: unknown,
  now: number,
): Promise<AccessResult> {
  const head = actionSchema.safeParse(body);
  if (!head.success) return { ok: false };
  const schema = LOSSES[`${event}.${head.data.action}`];
  if (schema === undefined) return { ok: true, changed: [] };
  const loss = schema.safeParse(body);
  if (!loss.success) return { ok: false };
  if (loss.data === null) return { ok: true, changed: [] };
  const changed =
    "revoked" in loss.data
      ? await markRevoked(db, loss.data.revoked, now)
      : await dropInstallation(
          db,
          loss.data.installation,
          loss.data.account,
          now,
        );
  return { ok: true, changed };
}

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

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
       RETURNING id, login, ${wireStateSql("accounts")} AS state`,
    )
    .bind(accountId, now)
    .all<Account>();
  return results;
}

/**
 * Removes the installation from one account, or from every account that has
 * it when `accountId` is null, in one transaction. Each account that had it
 * and has no other is marked `needsReconnect` and answered as
 * `appNotInstalled`, an already revoked one included, since that changes
 * what its devices show.
 */
async function dropInstallation(
  db: D1Database,
  installationId: number,
  accountId: number | null,
  now: number,
): Promise<Account[]> {
  const [marked] = await db.batch<Account>([
    // Marked before the rows go, while they still say who had it.
    db
      .prepare(
        `UPDATE accounts SET state = 'needsReconnect', updated_at = ?2
          WHERE id IN (
              SELECT account_id FROM account_installations
               WHERE installation_id = ?1
                 AND (?3 IS NULL OR account_id = ?3))
            AND NOT EXISTS (
              SELECT 1 FROM account_installations o
               WHERE o.account_id = accounts.id AND o.installation_id <> ?1)
         RETURNING id, login, 'appNotInstalled' AS state`,
        // Not wireStateSql: the installation is deleted after this, and an
        // account answered here has no other, so it is `appNotInstalled`.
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

/**
 * One silent push to each of `devices` (those linked to a changed account),
 * carrying the changed accounts it hears and no commits. Failures are left
 * to the device's next registration, whose answer carries the same state.
 */
export async function tellDevices(
  env: Env,
  deliveryId: string,
  changed: readonly Account[],
  devices: readonly LinkedDevice[],
): Promise<void> {
  const outcomes = await Promise.allSettled(
    devices.map((device) => {
      const hears = new Set(device.accountIds);
      const payload = accountsPayload(changed.filter((a) => hears.has(a.id)));
      return pushToDevice(env, device, buildSilentPushPayload(payload));
    }),
  );
  for (const o of outcomes) {
    if (o.status === "rejected") console.error("access: push failed", o.reason);
  }
  console.log(
    `webhook ${deliveryId}: ${changed.length} accounts changed, ` +
      `told ${devices.length} devices`,
  );
}

/**
 * The push payload for accounts whose state changed, and no commits.
 * `buildPushPayload` keeps it within the contract's size; a device hears at
 * most LINK_KEYS_MAX (10) accounts of under 100 bytes each, so all of them
 * fit.
 */
export function accountsPayload(accounts: readonly Account[]): PushPayload {
  return buildPushPayload([], undefined, accounts);
}
