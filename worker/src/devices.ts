/**
 * Devices (#90): registration by link key, unregistering and device state.
 *
 *   POST   /device/register     push token + environment + link keys
 *                               → one result per key
 *   DELETE /device/:pushToken   → 204; the device and its links are gone
 *   PUT    /device/state        push mode, "goal met until", commits left,
 *                               with the device's link keys → 204
 *
 * A device is its own random ID (the contract's `deviceId`), never a GitHub
 * user: it hears the commits of each account whose link key it presented at
 * its last registration. Every route checks App Check, validates with the
 * contract's schemas and answers errors with the contract's error body.
 *
 * `updated_at` on a device row is when it last registered. `PUT
 * /device/state` doesn't change it, so APNs' "invalid since" time can be
 * compared with it (see `pushToDevice` in apns.ts).
 */

import { Hono, type Context } from "hono";

import { requireAppCheck } from "./app-check";
import { callerVersion } from "./app-version";
import {
  deviceStateRequestSchema,
  pushToken as pushTokenSchema,
  registerRequestSchema,
  type Account,
  type AccountState,
  type ErrorBody,
  type PushEnvironment,
  type PushMode,
  type RegisterResponse,
  type RegisterResult,
} from "./contract";
import type { Env } from "./env";
import { contractError, parseBody, parseLinkKeys, unixNow } from "./errors";
import { hashLinkKey } from "./link-keys";

interface DevicesEnv {
  Bindings: Env;
}

/** Seconds a rate-limited caller is told to wait: the limiters' period. */
export const RATE_LIMIT_RETRY_AFTER = 60; // keep in step with wrangler.toml

// ---------------------------------------------------------------------------
// Routes
// ---------------------------------------------------------------------------

export const devices = new Hono<DevicesEnv>();

devices.use("*", requireAppCheck);

devices.onError((err, c) => {
  console.error("devices: unhandled", err);
  return contractError(c, "internal");
});

devices.post("/register", async (c) => {
  const body = await parseBody(c, registerRequestSchema);
  if (!body.ok) return body.response;
  const { deviceId, pushToken, environment, linkKeys } = body.data;

  if (!(await withinLimit(c.env.REGISTER_RATE_LIMIT, `device:${deviceId}`))) {
    return rateLimited(c);
  }

  const keyAccounts = await accountsForKeys(
    c.env.DB,
    await Promise.all(linkKeys.map(hashLinkKey)),
  );
  const results: RegisterResult[] = keyAccounts.map((account) => {
    if (account === null) return { status: "refused", code: "badLinkKey" };
    if (account.state !== "active") {
      return { status: "refused", code: account.state };
    }
    return { status: "linked", account };
  });
  const accountIds = uniqueAccounts(
    keyAccounts.filter((a) => a?.state === "active"),
  ).map((a) => a.id);
  await saveRegistration(c.env.DB, {
    deviceId,
    pushToken,
    environment,
    accountIds,
    now: unixNow(),
  });
  // Like the rest of a registration, only with a valid key.
  if (accountIds.length > 0) {
    await keepAppVersion(
      c.env.DB,
      deviceId,
      callerVersion(c)?.full ?? null,
    ).catch((err: unknown) => console.error("app version: not kept", err));
  }

  const response: RegisterResponse = { results };
  return c.json(response, 200);
});

devices.delete("/:pushToken", async (c) => {
  const token = pushTokenSchema.safeParse(c.req.param("pushToken"));
  if (!token.success) {
    return contractError(c, "invalidRequest", "push token");
  }
  const db = c.env.DB;
  // 204 whether or not it was registered, so a retry after a lost answer
  // isn't an error.
  await db.batch(deleteDevicesWhere(db, "push_token = ?1", token.data));
  return c.body(null, 204);
});

devices.put("/state", async (c) => {
  const body = await parseBody(c, deviceStateRequestSchema);
  if (!body.ok) return body.response;
  const keys = parseLinkKeys(c);
  if (keys === null) return contractError(c, "invalidRequest", "link keys");
  const { deviceId, pushMode, goalMetUntil, commitsLeft } = body.data;

  const db = c.env.DB;
  const hashes = await Promise.all(keys.map(hashLinkKey));
  // Exactly as sent: a field left out clears it. Only with a key of one of
  // the device's accounts; why not is looked up only when nothing changed.
  const updated = await db
    .prepare(
      `UPDATE devices
          SET push_mode = ?2, goal_met_until = ?3, commits_left = ?4
        WHERE device_id = ?1
          AND EXISTS (
            SELECT 1 FROM device_accounts d
              JOIN link_keys k ON k.account_id = d.account_id
             WHERE d.device_id = ?1
               AND k.key_hash IN (${placeholders(hashes.length, 5)}))`,
    )
    .bind(
      deviceId,
      pushMode,
      goalMetUntil ?? null,
      commitsLeft ?? null,
      ...hashes,
    )
    .run();
  if (!updated.meta.changes) {
    const device = await db
      .prepare("SELECT 1 AS found FROM devices WHERE device_id = ?1")
      .bind(deviceId)
      .first();
    return device === null
      ? contractError(c, "notFound", "device")
      : contractError(c, "badLinkKey", "no key of the device's accounts");
  }
  return c.body(null, 204);
});

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

interface Registration {
  readonly deviceId: string;
  readonly pushToken: string;
  readonly environment: PushEnvironment;
  readonly accountIds: readonly number[];
  readonly now: number;
}

/**
 * Saves a registration in one transaction: this device's links become
 * exactly `accountIds`.
 *
 * With at least one account, another device holding this push token (the app
 * was reinstalled and made a new device ID) is removed with its links, and
 * this device's token and environment are replaced, keeping its state.
 *
 * With none, nothing changes: a caller with no valid key can't add a
 * device, take a push token from one, or clear a device's links.
 */
async function saveRegistration(
  db: D1Database,
  r: Registration,
): Promise<void> {
  if (r.accountIds.length === 0) return;
  await db.batch([
    ...deleteDevicesWhere(
      db,
      "push_token = ?2 AND device_id <> ?1",
      r.deviceId,
      r.pushToken,
    ),
    db
      .prepare(
        `INSERT INTO devices
           (device_id, push_token, environment, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?4)
         ON CONFLICT (device_id) DO UPDATE SET
           push_token  = excluded.push_token,
           environment = excluded.environment,
           updated_at  = excluded.updated_at`,
      )
      .bind(r.deviceId, r.pushToken, r.environment, r.now),
    db
      .prepare("DELETE FROM device_accounts WHERE device_id = ?1")
      .bind(r.deviceId),
    db
      .prepare(
        // Only accounts that still exist, so a registration that races a
        // removal can't link the device to an account that is gone.
        `INSERT INTO device_accounts (device_id, account_id)
         SELECT ?1, id FROM accounts
          WHERE id IN (${placeholders(r.accountIds.length, 2)})`,
      )
      .bind(r.deviceId, ...r.accountIds),
  ]);
}

/**
 * Keeps the version and build a device registered with, or null when it named
 * none. Apart from `saveRegistration`, so that failing to keep it, as on a
 * database without migration 0004, never fails the registration.
 */
async function keepAppVersion(
  db: D1Database,
  deviceId: string,
  appVersion: string | null,
): Promise<void> {
  await db
    .prepare(
      `UPDATE devices SET app_version = ?2
        WHERE device_id = ?1 AND app_version IS NOT ?2`,
    )
    .bind(deviceId, appVersion)
    .run();
}

/**
 * Statements that delete the devices matching `where` (a condition on
 * `devices`, with `binds` as its parameters) and their links, links first.
 * Every path that removes a device goes through here, so none leaves links
 * behind. (The schema's ON DELETE CASCADE would too; this doesn't depend on
 * D1 enforcing it.)
 */
export function deleteDevicesWhere(
  db: D1Database,
  where: string,
  ...binds: unknown[]
): D1PreparedStatement[] {
  return [
    db
      .prepare(
        `DELETE FROM device_accounts WHERE device_id IN
           (SELECT device_id FROM devices WHERE ${where})`,
      )
      .bind(...binds),
    db.prepare(`DELETE FROM devices WHERE ${where}`).bind(...binds),
  ];
}

/**
 * Removes a device and its links after APNs said its token is dead, while
 * its row still holds `pushToken` and it last registered at or before
 * `registeredBy` (Unix seconds).
 */
export async function removeDeadDevice(
  db: D1Database,
  deviceId: string,
  pushToken: string,
  registeredBy: number,
): Promise<void> {
  await db.batch(
    deleteDevicesWhere(
      db,
      "device_id = ?1 AND push_token = ?2 AND updated_at <= ?3",
      deviceId,
      pushToken,
      registeredBy,
    ),
  );
}

/** Moves a device to the push environment its token turned out to be for. */
export async function moveDevice(
  db: D1Database,
  deviceId: string,
  pushToken: string,
  environment: PushEnvironment,
): Promise<void> {
  await db
    .prepare(
      `UPDATE devices SET environment = ?3
        WHERE device_id = ?1 AND push_token = ?2`,
    )
    .bind(deviceId, pushToken, environment)
    .run();
}

/**
 * The state devices hear for the `accounts` row named `table`, as SQL. The
 * database keeps only `active` and `needsReconnect`; one marked
 * `needsReconnect` with no installation left is answered as
 * `appNotInstalled`, since reconnecting can't help it until the App is
 * installed again.
 */
export function wireStateSql(table: string): string {
  return `CASE WHEN ${table}.state = 'needsReconnect' AND NOT EXISTS (
            SELECT 1 FROM account_installations i
             WHERE i.account_id = ${table}.id)
          THEN 'appNotInstalled' ELSE ${table}.state END`;
}

/** An account that has a row: every state but `removed`. */
export type StoredAccount = Account & {
  readonly state: Exclude<AccountState, "removed">;
};

/**
 * The account each link key belongs to, given the keys' hashes, in their
 * order: null for a key the Worker doesn't know (or whose account was
 * removed). One query.
 * Each in the state devices hear (`wireStateSql`).
 */
export async function accountsForKeys(
  db: D1Database,
  hashes: readonly string[],
): Promise<(StoredAccount | null)[]> {
  const { results } = await db
    .prepare(
      `SELECT k.key_hash, a.id, a.login, ${wireStateSql("a")} AS state
         FROM link_keys k JOIN accounts a ON a.id = k.account_id
        WHERE k.key_hash IN (${placeholders(hashes.length)})`,
    )
    .bind(...hashes)
    .all<{
      key_hash: string;
      id: number;
      login: string;
      state: StoredAccount["state"];
    }>();
  const byHash = new Map(
    results.map((r) => [
      r.key_hash,
      { id: r.id, login: r.login, state: r.state },
    ]),
  );
  return hashes.map((h) => byHash.get(h) ?? null);
}

/** Each account once, in order, leaving out the nulls of refused keys. */
export function uniqueAccounts(found: readonly (Account | null)[]): Account[] {
  const seen = new Set<number>();
  return found.filter((a): a is Account => {
    if (a === null || seen.has(a.id)) return false;
    seen.add(a.id);
    return true;
  });
}

/** A device that hears some of the given accounts, for sending pushes (#91). */
export interface LinkedDevice {
  readonly deviceId: string;
  readonly pushToken: string;
  readonly environment: PushEnvironment;
  readonly pushMode: PushMode;
  readonly goalMetUntil: number | null;
  readonly commitsLeft: number | null;
  /** Which of the asked-for accounts it hears, ascending. */
  readonly accountIds: readonly number[];
}

/** Every device linked to any of `accountIds`, each once. */
export async function devicesForAccounts(
  db: D1Database,
  accountIds: readonly number[],
): Promise<LinkedDevice[]> {
  if (accountIds.length === 0) return [];
  const { results } = await db
    .prepare(
      `SELECT d.device_id, d.push_token, d.environment, d.push_mode,
              d.goal_met_until, d.commits_left, l.account_id
         FROM device_accounts l JOIN devices d ON d.device_id = l.device_id
        WHERE l.account_id IN (${placeholders(accountIds.length)})
        ORDER BY d.device_id, l.account_id`,
    )
    .bind(...accountIds)
    .all<{
      device_id: string;
      push_token: string;
      environment: PushEnvironment;
      push_mode: PushMode;
      goal_met_until: number | null;
      commits_left: number | null;
      account_id: number;
    }>();
  const byDevice = new Map<string, LinkedDevice & { accountIds: number[] }>();
  for (const r of results) {
    const known = byDevice.get(r.device_id);
    if (known) {
      known.accountIds.push(r.account_id);
      continue;
    }
    byDevice.set(r.device_id, {
      deviceId: r.device_id,
      pushToken: r.push_token,
      environment: r.environment,
      pushMode: r.push_mode,
      goalMetUntil: r.goal_met_until,
      commitsLeft: r.commits_left,
      accountIds: [r.account_id],
    });
  }
  return [...byDevice.values()];
}

// ---------------------------------------------------------------------------
// Shared with log.ts
// ---------------------------------------------------------------------------

/** `?n, ?n+1, …` for an IN list of `count` values, starting at `?first`. */
export function placeholders(count: number, first = 1): string {
  return Array.from({ length: count }, (_, i) => `?${first + i}`).join(", ");
}

/** Whether the limiter lets `key` through. */
export async function withinLimit(
  limiter: RateLimit,
  key: string,
): Promise<boolean> {
  const { success } = await limiter.limit({ key });
  return success;
}

/** The contract's `rateLimited` answer, with when to try again. */
export function rateLimited(c: Context): Response {
  const body: ErrorBody = {
    code: "rateLimited",
    retryAfter: RATE_LIMIT_RETRY_AFTER,
  };
  c.header("retry-after", String(RATE_LIMIT_RETRY_AFTER));
  return c.json(body, 429);
}
