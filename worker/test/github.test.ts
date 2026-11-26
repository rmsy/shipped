import { describe, it, expect } from "vitest";

import {
  computeHmacHex,
  extractInstallationId,
  issuesEventSchema,
  packDescriptorsForDevices,
  pullRequestEventSchema,
  pushEventSchema,
  verifyWebhookSignature,
} from "../src/github";
import type { DeviceRow } from "../src/devices";
import pushPayload from "./fixtures/push.json";
import prMergedPayload from "./fixtures/pull_request_closed_merged.json";
import prOpenedPayload from "./fixtures/pull_request_opened.json";
import issuesClosedPayload from "./fixtures/issues_closed.json";

// The HMAC tests below sign `pushRaw` with a test secret and verify the result.
// Whatever string we pass to signWebhook/computeHmacHex must be byte-identical
// to what we pass to verifyWebhookSignature — the source file's whitespace is
// irrelevant because the Worker in prod signs whatever GitHub sent it. Using
// JSON.stringify on the imported object yields a stable string for both sides.
const pushRaw = JSON.stringify(pushPayload);
const prMergedRaw = JSON.stringify(prMergedPayload);
const prOpenedRaw = JSON.stringify(prOpenedPayload);
const issuesClosedRaw = JSON.stringify(issuesClosedPayload);

const device = (over: Partial<DeviceRow> = {}): DeviceRow => ({
  apns_token: "deadbeef".repeat(8),
  github_login: "alice",
  installation_id: 42,
  bundle_id: "me.isaacmoore.shipped",
  env: "prod",
  created_at: "2026-04-17T00:00:00Z",
  last_seen: "2026-04-17T00:00:00Z",
  ...over,
});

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
      pushRaw.replace("acme", "evil"),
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

describe("Zod schemas", () => {
  it("parses a realistic push payload", () => {
    const parsed = pushEventSchema.safeParse(JSON.parse(pushRaw));
    expect(parsed.success).toBe(true);
  });

  it("parses a pull_request closed+merged payload", () => {
    const parsed = pullRequestEventSchema.safeParse(JSON.parse(prMergedRaw));
    expect(parsed.success).toBe(true);
    if (parsed.success) {
      expect(parsed.data.pull_request.merged).toBe(true);
    }
  });

  it("parses an issues closed payload", () => {
    const parsed = issuesEventSchema.safeParse(JSON.parse(issuesClosedRaw));
    expect(parsed.success).toBe(true);
  });

  it("tolerates extra/unknown fields via passthrough", () => {
    const raw = JSON.parse(pushRaw);
    raw.commits[0].extra_future_field = { nested: "ok" };
    const parsed = pushEventSchema.safeParse(raw);
    expect(parsed.success).toBe(true);
  });

  it("fails when required fields are missing", () => {
    const raw = JSON.parse(pushRaw);
    delete raw.repository;
    const parsed = pushEventSchema.safeParse(raw);
    expect(parsed.success).toBe(false);
  });
});

describe("packDescriptorsForDevices", () => {
  it("emits delta=2 for push with two commits by target login", () => {
    const out = packDescriptorsForDevices({
      eventName: "push",
      deliveryId: "delivery-1",
      rawEvent: JSON.parse(pushRaw),
      devices: [device({ github_login: "alice" })],
      now: "2026-04-17T18:42:00Z",
    });
    expect(out).toHaveLength(1);
    expect(out[0]?.descriptor.delta).toBe(2);
    expect(out[0]?.descriptor.kind).toBe("push");
    expect(out[0]?.descriptor.repo).toBe("acme/shipped");
    expect(out[0]?.descriptor.author).toBe("alice");
    expect(out[0]?.descriptor.at).toBe("2026-04-17T18:42:00Z");
  });

  it("skips devices whose login authored zero commits", () => {
    const out = packDescriptorsForDevices({
      eventName: "push",
      deliveryId: "delivery-2",
      rawEvent: JSON.parse(pushRaw),
      devices: [device({ github_login: "zoe" })],
    });
    expect(out).toHaveLength(0);
  });

  it("emits one descriptor per matching device for multi-device push", () => {
    const out = packDescriptorsForDevices({
      eventName: "push",
      deliveryId: "d",
      rawEvent: JSON.parse(pushRaw),
      devices: [
        device({ github_login: "alice", apns_token: "a".repeat(64) }),
        device({ github_login: "bob", apns_token: "b".repeat(64) }),
        device({ github_login: "zoe", apns_token: "c".repeat(64) }),
      ],
    });
    expect(out.map((p) => p.device.github_login)).toEqual(["alice", "bob"]);
    expect(
      out.find((p) => p.device.github_login === "alice")?.descriptor.delta,
    ).toBe(2);
    expect(
      out.find((p) => p.device.github_login === "bob")?.descriptor.delta,
    ).toBe(1);
  });

  it("ignores pull_request actions other than closed", () => {
    const out = packDescriptorsForDevices({
      eventName: "pull_request",
      deliveryId: "d",
      rawEvent: JSON.parse(prOpenedRaw),
      devices: [device()],
    });
    expect(out).toHaveLength(0);
  });

  it("packs pull_request.closed with merged flag and delta=1", () => {
    const out = packDescriptorsForDevices({
      eventName: "pull_request",
      deliveryId: "d",
      rawEvent: JSON.parse(prMergedRaw),
      devices: [device({ github_login: "carol" })],
    });
    expect(out).toHaveLength(1);
    expect(out[0]?.descriptor.kind).toBe("pr_closed");
    expect(out[0]?.descriptor.merged).toBe(true);
    expect(out[0]?.descriptor.delta).toBe(1);
    expect(out[0]?.descriptor.actor).toBe("carol");
    expect(out[0]?.descriptor.author).toBe("alice");
  });

  it("packs issues.closed with delta=1", () => {
    const out = packDescriptorsForDevices({
      eventName: "issues",
      deliveryId: "d",
      rawEvent: JSON.parse(issuesClosedRaw),
      devices: [device({ github_login: "alice" })],
    });
    expect(out).toHaveLength(1);
    expect(out[0]?.descriptor.kind).toBe("issue_closed");
    expect(out[0]?.descriptor.author).toBe("dave");
    expect(out[0]?.descriptor.actor).toBe("alice");
  });

  // The PR fixture is authored by alice and closed by carol; the issue
  // fixture is authored by dave and closed by alice.
  it.each([
    ["pull_request", prMergedRaw, "Carol", "alice"],
    ["issues", issuesClosedRaw, "ALICE", "dave"],
  ])(
    "sends %s.closed only to the devices of whoever closed it",
    (eventName, raw, closer, author) => {
      const closerPhone = device({ github_login: closer, apns_token: "aa" });
      const closerTablet = device({ github_login: closer, apns_token: "bb" });
      const out = packDescriptorsForDevices({
        eventName,
        deliveryId: "d",
        rawEvent: JSON.parse(raw),
        devices: [
          closerPhone,
          device({ github_login: author, apns_token: "cc" }),
          device({ github_login: "bystander", apns_token: "dd" }),
          closerTablet,
        ],
      });
      expect(out.map((p) => p.device)).toEqual([closerPhone, closerTablet]);
    },
  );

  it.each([
    ["pull_request", prMergedRaw],
    ["issues", issuesClosedRaw],
  ])(
    "sends %s.closed to nobody when the closer has no device",
    (eventName, raw) => {
      const out = packDescriptorsForDevices({
        eventName,
        deliveryId: "d",
        rawEvent: JSON.parse(raw),
        devices: [device({ github_login: "bystander" })],
      });
      expect(out).toHaveLength(0);
    },
  );

  it("ignores unknown event names", () => {
    const out = packDescriptorsForDevices({
      eventName: "star",
      deliveryId: "d",
      rawEvent: JSON.parse(pushRaw),
      devices: [device()],
    });
    expect(out).toHaveLength(0);
  });

  it("ignores malformed payloads for known events", () => {
    const out = packDescriptorsForDevices({
      eventName: "push",
      deliveryId: "d",
      rawEvent: { not: "a push" },
      devices: [device()],
    });
    expect(out).toHaveLength(0);
  });
});

describe("extractInstallationId", () => {
  it("pulls installation.id out", () => {
    expect(extractInstallationId(JSON.parse(pushRaw))).toBe(42);
  });
  it("returns null when missing", () => {
    expect(extractInstallationId({ foo: 1 })).toBe(null);
  });
});
