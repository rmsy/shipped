import { describe, it, expect } from "vitest";

import {
  computeHmacHex,
  pullRequestClosedSchema,
  pushEventSchema,
  verifyWebhookSignature,
} from "../src/github";
import squashPush from "../../contract/fixtures/github/push/squash-merged-to-main.json";
import branchDeleted from "../../contract/fixtures/github/push/branch-deleted.json";
import squashPr from "../../contract/fixtures/github/pull_request/closed-squash-merged.json";

// Signed as GitHub would sign it: the bytes verified are the bytes signed.
const pushRaw = JSON.stringify(squashPush);

describe("verifyWebhookSignature", () => {
  const secret = "super-secret";

  it("accepts a valid sha256= signature", async () => {
    const mac = await computeHmacHex(pushRaw, secret);
    const ok = await verifyWebhookSignature(pushRaw, `sha256=${mac}`, secret);
    expect(ok).toBe(true);
  });

  it("rejects a signature computed with the wrong secret", async () => {
    const mac = await computeHmacHex(pushRaw, "other-secret");
    const ok = await verifyWebhookSignature(pushRaw, `sha256=${mac}`, secret);
    expect(ok).toBe(false);
  });

  it("rejects when the body was tampered", async () => {
    const mac = await computeHmacHex(pushRaw, secret);
    const ok = await verifyWebhookSignature(
      pushRaw.replace("octo-shipper", "evil-shipper"),
      `sha256=${mac}`,
      secret,
    );
    expect(ok).toBe(false);
  });

  it("rejects a missing header", async () => {
    const ok = await verifyWebhookSignature(pushRaw, null, secret);
    expect(ok).toBe(false);
  });

  it("rejects a malformed header prefix", async () => {
    const mac = await computeHmacHex(pushRaw, secret);
    const ok = await verifyWebhookSignature(pushRaw, `md5=${mac}`, secret);
    expect(ok).toBe(false);
  });

  it("rejects non-hex signature bytes", async () => {
    const ok = await verifyWebhookSignature(
      pushRaw,
      "sha256=not-hex!!",
      secret,
    );
    expect(ok).toBe(false);
  });

  it("rejects odd-length hex", async () => {
    const ok = await verifyWebhookSignature(pushRaw, "sha256=abc", secret);
    expect(ok).toBe(false);
  });
});

describe("Zod schemas, on GitHub's recorded deliveries", () => {
  it("reads the squash merge's push", () => {
    const parsed = pushEventSchema.parse(squashPush);
    expect(parsed).toMatchObject({
      ref: "refs/heads/main",
      deleted: false,
      installation: { id: 70000002 },
      repository: {
        full_name: "octo-shipper/hello-world",
        default_branch: "main",
      },
      sender: { id: 5550001, login: "octo-shipper", type: "User" },
    });
    expect(parsed.commits).toHaveLength(1);
    expect(parsed.commits[0]).toMatchObject({
      id: "f77695ae7ad3ec2fa6e918b510913320e4ad7ea5",
      distinct: true,
      author: { email: "octo-shipper@example.com", username: "octo-shipper" },
    });
  });

  it("reads the push that deleted a branch", () => {
    expect(pushEventSchema.parse(branchDeleted)).toMatchObject({
      deleted: true,
      commits: [],
    });
  });

  it("reads the merged pull request", () => {
    expect(pullRequestClosedSchema.parse(squashPr).pull_request).toMatchObject({
      merged: true,
      merge_commit_sha: "f77695ae7ad3ec2fa6e918b510913320e4ad7ea5",
      commits: 5,
      user: { id: 5550001, login: "octo-shipper" },
      base: { ref: "main" },
    });
  });

  it("refuses a push missing what counting reads", () => {
    const { commits: _commits, ...noCommits } = squashPush;
    expect(pushEventSchema.safeParse(noCommits).success).toBe(false);
    const badSha = {
      ...squashPush,
      commits: [{ ...squashPush.commits[0], id: "f77695ae" }],
    };
    expect(pushEventSchema.safeParse(badSha).success).toBe(false);
    const badRepo = {
      ...squashPush,
      repository: { ...squashPush.repository, full_name: "no-slash" },
    };
    expect(pushEventSchema.safeParse(badRepo).success).toBe(false);
  });
});
