/**
 * Link keys: how a device proves it may use a linked GitHub account without
 * holding a GitHub token (architecture, "Linked GitHub accounts").
 *
 * A key is 256 random bits, base64url without padding (the contract's
 * `linkKey`). The Worker hands it out once, at connect, and keeps only its
 * SHA-256. A plain hash is enough here, unlike for emails: the key is random,
 * so its hash can't be reversed by guessing.
 *
 * Every comparison of a presented key with a stored hash is constant-time.
 * Lookups by hash go through an index, which is not, but that leaks nothing
 * useful: to learn anything from timing, an attacker would have to choose
 * hashes, and they can only choose keys.
 */

const KEY_BYTES = 32;

/** A new random link key, base64url without padding (43 characters). */
export function newLinkKey(): string {
  const bytes = new Uint8Array(KEY_BYTES);
  crypto.getRandomValues(bytes);
  return base64url(bytes);
}

/** The stored form of a link key: its SHA-256, lower-case hex. */
export async function hashLinkKey(key: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(key),
  );
  return hex(new Uint8Array(digest));
}

/**
 * Whether `hash` is one of `storedHashes`. Compares against every stored
 * hash, without stopping at a match, each in constant time.
 */
export function hashMatchesAny(
  hash: string,
  storedHashes: readonly string[],
): boolean {
  const encoder = new TextEncoder();
  const presented = encoder.encode(hash);
  let found = false;
  for (const stored of storedHashes) {
    const candidate = encoder.encode(stored);
    // timingSafeEqual throws on a length mismatch, and every stored hash has
    // the same length, so a mismatch reveals nothing about the key.
    if (candidate.byteLength !== presented.byteLength) continue;
    if (crypto.subtle.timingSafeEqual(candidate, presented)) found = true;
  }
  return found;
}

/**
 * Whether any of `keys` is a link key of account `accountId`. An account
 * that doesn't exist has no keys, so the answer is the same as for a wrong
 * key, and a caller can't tell which IDs are connected.
 */
export async function accountHasKey(
  db: D1Database,
  accountId: number,
  keys: readonly string[],
): Promise<boolean> {
  const [{ results }, presented] = await Promise.all([
    db
      .prepare("SELECT key_hash FROM link_keys WHERE account_id = ?1")
      .bind(accountId)
      .all<{ key_hash: string }>(),
    Promise.all(keys.map(hashLinkKey)),
  ]);
  const stored = results.map((r) => r.key_hash);
  // No early exit: every presented key is compared with every stored hash.
  return presented
    .map((hash) => hashMatchesAny(hash, stored))
    .reduce((a, b) => a || b, false);
}

/**
 * The account a link key belongs to, or null for an unknown key. For the
 * routes that take keys without an account ID (registration and the log).
 */
export async function accountForKey(
  db: D1Database,
  key: string,
): Promise<number | null> {
  const row = await db
    .prepare("SELECT account_id FROM link_keys WHERE key_hash = ?1")
    .bind(await hashLinkKey(key))
    .first<{ account_id: number }>();
  return row?.account_id ?? null;
}

/** Statement that stores a new key's hash for `accountId`. */
export function insertKeyStatement(
  db: D1Database,
  accountId: number,
  keyHash: string,
  now: number,
): D1PreparedStatement {
  return db
    .prepare(
      "INSERT INTO link_keys (key_hash, account_id, created_at) VALUES (?1, ?2, ?3)",
    )
    .bind(keyHash, accountId, now);
}

function base64url(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function hex(bytes: Uint8Array): string {
  let out = "";
  for (const b of bytes) out += b.toString(16).padStart(2, "0");
  return out;
}
