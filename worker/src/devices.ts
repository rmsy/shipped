/**
 * Typed D1 CRUD for the `devices` table. Every query uses a prepared
 * statement; nothing here interpolates user input into SQL.
 */

export interface DeviceRow {
  readonly apns_token: string;
  readonly github_login: string;
  readonly installation_id: number;
  readonly bundle_id: string;
  readonly env: "prod" | "dev";
  readonly created_at: string;
  readonly last_seen: string;
}

export interface RegisterDeviceInput {
  readonly apnsToken: string;
  readonly githubLogin: string;
  readonly installationId: number;
  readonly bundleId: string;
  readonly env: "prod" | "dev";
}

/**
 * Upsert a single (token, installation) pair. We refresh `last_seen` and
 * `github_login` if the user reconnected under a different account on the
 * same device.
 */
export async function registerDevice(
  db: D1Database,
  input: RegisterDeviceInput,
): Promise<void> {
  await db
    .prepare(
      `INSERT INTO devices (apns_token, github_login, installation_id, bundle_id, env)
       VALUES (?1, ?2, ?3, ?4, ?5)
       ON CONFLICT(apns_token, installation_id) DO UPDATE SET
         github_login = excluded.github_login,
         bundle_id    = excluded.bundle_id,
         env          = excluded.env,
         last_seen    = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')`,
    )
    .bind(
      input.apnsToken,
      input.githubLogin,
      input.installationId,
      input.bundleId,
      input.env,
    )
    .run();
}

/** All devices registered against a given installation id. */
export async function findByInstallation(
  db: D1Database,
  installationId: number,
): Promise<readonly DeviceRow[]> {
  const result = await db
    .prepare(
      `SELECT apns_token, github_login, installation_id, bundle_id, env, created_at, last_seen
         FROM devices
        WHERE installation_id = ?1`,
    )
    .bind(installationId)
    .all<DeviceRow>();
  return result.results;
}

/** Delete every row for a given APNs token (across all installations). */
export async function deleteByToken(
  db: D1Database,
  apnsToken: string,
): Promise<number> {
  const result = await db
    .prepare(`DELETE FROM devices WHERE apns_token = ?1`)
    .bind(apnsToken)
    .run();
  return result.meta.changes ?? 0;
}

/**
 * Delete the exact (token, installation_id) pair. Used when APNs reports a
 * token as permanently unregistered — we only kill the rows for that device,
 * not every installation that shared the same user.
 */
export async function deleteByTokenAndInstallation(
  db: D1Database,
  apnsToken: string,
  installationId: number,
): Promise<number> {
  const result = await db
    .prepare(
      `DELETE FROM devices WHERE apns_token = ?1 AND installation_id = ?2`,
    )
    .bind(apnsToken, installationId)
    .run();
  return result.meta.changes ?? 0;
}

/** Bump `last_seen` to now for an (token, installation) pair. */
export async function touchLastSeen(
  db: D1Database,
  apnsToken: string,
  installationId: number,
): Promise<void> {
  await db
    .prepare(
      `UPDATE devices
          SET last_seen = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE apns_token = ?1 AND installation_id = ?2`,
    )
    .bind(apnsToken, installationId)
    .run();
}
