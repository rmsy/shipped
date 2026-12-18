/**
 * Small byte helpers the Worker shares: hex and base64url text, and the one
 * constant-time compare. Each has a single copy here (#264).
 */

/** Lower-case hex, two characters a byte. */
export function hex(bytes: Uint8Array): string {
  let out = "";
  for (const b of bytes) out += b.toString(16).padStart(2, "0");
  return out;
}

/** The bytes of a hex string (either case), or null if it isn't one. */
export function hexToBytes(text: string): Uint8Array | null {
  if (text.length === 0 || text.length % 2 !== 0) return null;
  if (!/^[0-9a-fA-F]+$/.test(text)) return null;
  const out = new Uint8Array(text.length / 2);
  for (let i = 0; i < out.length; i += 1) {
    out[i] = parseInt(text.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

/** Base64url without padding (RFC 4648 §5), as JWTs and link keys use. */
export function base64url(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/**
 * Whether `a` and `b` hold the same bytes, compared in constant time with
 * the runtime's `crypto.subtle.timingSafeEqual`. Different lengths answer
 * false at once: every caller compares values whose length is public (a
 * digest, or a header the caller sent), so that reveals nothing.
 */
export function bytesEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.byteLength !== b.byteLength) return false;
  return crypto.subtle.timingSafeEqual(a, b);
}
