import { beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import { linkKey } from "../src/contract";
import {
  accountForKey,
  accountHasKey,
  hashLinkKey,
  hashMatchesAny,
  insertKeyStatement,
  newLinkKey,
} from "../src/link-keys";
import { resetDb } from "./helpers";

beforeEach(async () => {
  await resetDb();
});

function decodeBase64url(s: string): Uint8Array {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4));
  return Uint8Array.from(bin, (ch) => ch.charCodeAt(0));
}

async function seedAccount(id: number, keys: readonly string[]): Promise<void> {
  await env.DB.prepare(
    "INSERT INTO accounts (id, login, created_at, updated_at) VALUES (?1, ?2, 0, 0)",
  )
    .bind(id, `user${id}`)
    .run();
  for (const key of keys) {
    await insertKeyStatement(env.DB, id, await hashLinkKey(key), 0).run();
  }
}

describe("newLinkKey", () => {
  it("is 256 random bits in the contract's form", () => {
    const key = newLinkKey();
    expect(linkKey.safeParse(key).success).toBe(true);
    expect(key).toHaveLength(43);
    expect(decodeBase64url(key).byteLength).toBe(32);
  });

  it("never repeats", () => {
    const keys = new Set(Array.from({ length: 200 }, () => newLinkKey()));
    expect(keys.size).toBe(200);
  });
});

describe("hashLinkKey", () => {
  it("is the key's SHA-256 in lower-case hex", async () => {
    // SHA-256("abc"), from FIPS 180-2.
    expect(await hashLinkKey("abc")).toBe(
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    );
  });

  it("differs from the key and between keys", async () => {
    const a = newLinkKey();
    const b = newLinkKey();
    const hashA = await hashLinkKey(a);
    expect(hashA).toMatch(/^[0-9a-f]{64}$/);
    expect(hashA).not.toContain(a);
    expect(hashA).not.toBe(await hashLinkKey(b));
    expect(hashA).toBe(await hashLinkKey(a));
  });
});

describe("hashMatchesAny", () => {
  it("finds a hash among several and refuses one that isn't there", async () => {
    const stored = await Promise.all(
      [newLinkKey(), newLinkKey(), newLinkKey()].map(hashLinkKey),
    );
    expect(hashMatchesAny(stored[1] ?? "", stored)).toBe(true);
    expect(hashMatchesAny(await hashLinkKey(newLinkKey()), stored)).toBe(false);
  });

  it("refuses everything when nothing is stored", async () => {
    expect(hashMatchesAny(await hashLinkKey(newLinkKey()), [])).toBe(false);
  });

  it("refuses a hash of another length without throwing", () => {
    expect(hashMatchesAny("abc", ["a".repeat(64)])).toBe(false);
  });
});

describe("accountHasKey", () => {
  it("accepts any of the account's keys", async () => {
    const first = newLinkKey();
    const second = newLinkKey();
    await seedAccount(1, [first, second]);
    expect(await accountHasKey(env.DB, 1, [first])).toBe(true);
    expect(await accountHasKey(env.DB, 1, [second])).toBe(true);
    expect(await accountHasKey(env.DB, 1, [newLinkKey(), second])).toBe(true);
  });

  it("refuses another account's key and an unknown account", async () => {
    const mine = newLinkKey();
    const theirs = newLinkKey();
    await seedAccount(1, [mine]);
    await seedAccount(2, [theirs]);
    expect(await accountHasKey(env.DB, 1, [theirs])).toBe(false);
    expect(await accountHasKey(env.DB, 3, [mine])).toBe(false);
  });
});

describe("accountForKey", () => {
  it("names the key's account, or null for an unknown key", async () => {
    const key = newLinkKey();
    await seedAccount(7, [key]);
    expect(await accountForKey(env.DB, key)).toBe(7);
    expect(await accountForKey(env.DB, newLinkKey())).toBeNull();
  });
});
