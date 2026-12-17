/**
 * Keyed email hashes (architecture, security condition 1).
 *
 * Email addresses are easy to guess, so a plain hash of one can be reversed
 * by hashing candidates. The Worker stores an HMAC-SHA256 instead, keyed with
 * the EMAIL_HASH_KEY secret, which lives in the Worker's secrets and never in
 * the database. Someone holding only the database can't test a guess.
 *
 * Addresses are trimmed and lower-cased first, as GitHub matches them.
 */

import { hex } from "./link-keys";

/** The shortest EMAIL_HASH_KEY accepted: 32 characters. */
export const EMAIL_HASH_KEY_MIN_LENGTH = 32;

/** One HMAC key per isolate and secret, so it is imported once. */
let cached: { secret: string; key: Promise<CryptoKey> } | null = null;

function hmacKey(secret: string): Promise<CryptoKey> {
  if (secret.length < EMAIL_HASH_KEY_MIN_LENGTH) {
    // A missing or short secret would make the hashes guessable. Refuse to
    // hash rather than store something weaker than promised.
    throw new Error("EMAIL_HASH_KEY is missing or too short");
  }
  if (cached?.secret !== secret) {
    cached = {
      secret,
      key: crypto.subtle.importKey(
        "raw",
        new TextEncoder().encode(secret),
        { name: "HMAC", hash: "SHA-256" },
        false,
        ["sign"],
      ),
    };
  }
  return cached.key;
}

/** The address as it is hashed: trimmed and lower-cased. */
export function normalizeEmail(email: string): string {
  return email.trim().toLowerCase();
}

/** HMAC-SHA256 of the normalized address, lower-case hex. */
export async function emailHash(
  secret: string,
  email: string,
): Promise<string> {
  const mac = await crypto.subtle.sign(
    "HMAC",
    await hmacKey(secret),
    new TextEncoder().encode(normalizeEmail(email)),
  );
  return hex(new Uint8Array(mac));
}

/** Hashes of `emails`, without repeats. */
export async function emailHashes(
  secret: string,
  emails: readonly string[],
): Promise<string[]> {
  const unique = [...new Set(emails.map(normalizeEmail))];
  return Promise.all(unique.map((e) => emailHash(secret, e)));
}
