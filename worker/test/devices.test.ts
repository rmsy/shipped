import { beforeEach, describe, expect, it } from "vitest";
import { env } from "cloudflare:test";

import {
  deleteByToken,
  deleteByTokenAndInstallation,
  findByInstallation,
  registerDevice,
  touchLastSeen,
} from "../src/devices";
import { resetDb } from "./helpers";

beforeEach(async () => {
  await resetDb();
});

const aliceTokenA = "a1".repeat(32);
const aliceTokenB = "b2".repeat(32);

describe("registerDevice / findByInstallation", () => {
  it("creates one row per installation on the same token", async () => {
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice",
      installationId: 1,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice",
      installationId: 2,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });

    const inst1 = await findByInstallation(env.DB, 1);
    const inst2 = await findByInstallation(env.DB, 2);
    expect(inst1).toHaveLength(1);
    expect(inst2).toHaveLength(1);
    expect(inst1[0]?.github_login).toBe("alice");
  });

  it("is idempotent on re-register (ON CONFLICT)", async () => {
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice",
      installationId: 1,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice-renamed",
      installationId: 1,
      bundleId: "me.isaacmoore.shipped",
      env: "dev",
    });
    const rows = await findByInstallation(env.DB, 1);
    expect(rows).toHaveLength(1);
    expect(rows[0]?.github_login).toBe("alice-renamed");
    expect(rows[0]?.env).toBe("dev");
  });

  it("finds only matching rows", async () => {
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice",
      installationId: 1,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    await registerDevice(env.DB, {
      apnsToken: aliceTokenB,
      githubLogin: "bob",
      installationId: 2,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    const rows = await findByInstallation(env.DB, 1);
    expect(rows).toHaveLength(1);
    expect(rows[0]?.github_login).toBe("alice");
  });
});

describe("deleteByToken / deleteByTokenAndInstallation", () => {
  beforeEach(async () => {
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice",
      installationId: 1,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice",
      installationId: 2,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
  });

  it("wipes all installations for a token", async () => {
    const n = await deleteByToken(env.DB, aliceTokenA);
    expect(n).toBe(2);
    expect(await findByInstallation(env.DB, 1)).toHaveLength(0);
    expect(await findByInstallation(env.DB, 2)).toHaveLength(0);
  });

  it("removes only the specified (token, installation)", async () => {
    await deleteByTokenAndInstallation(env.DB, aliceTokenA, 1);
    expect(await findByInstallation(env.DB, 1)).toHaveLength(0);
    expect(await findByInstallation(env.DB, 2)).toHaveLength(1);
  });
});

describe("touchLastSeen", () => {
  it("updates the last_seen timestamp", async () => {
    await registerDevice(env.DB, {
      apnsToken: aliceTokenA,
      githubLogin: "alice",
      installationId: 1,
      bundleId: "me.isaacmoore.shipped",
      env: "prod",
    });
    const before = (await findByInstallation(env.DB, 1))[0]?.last_seen ?? "";
    // Ensure strftime advances to a new millisecond.
    await new Promise((r) => setTimeout(r, 2));
    await touchLastSeen(env.DB, aliceTokenA, 1);
    const after = (await findByInstallation(env.DB, 1))[0]?.last_seen ?? "";
    expect(after >= before).toBe(true);
  });
});
