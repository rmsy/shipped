/**
 * GitHub webhook plumbing:
 *
 *  - Constant-time HMAC-SHA256 verification of the raw request body.
 *  - Zod schemas for the only three events we subscribe to.
 *  - Pure event-packer that converts a parsed event + list of target devices
 *    into per-device silent-push descriptors (or drops the device if the
 *    event contributes nothing to its counts).
 */

import { z } from "zod";
import type { DeviceRow } from "./devices";

/** Hex-encode a byte array (lower-case, no separator). */
function bytesToHex(bytes: Uint8Array): string {
  let out = "";
  for (const b of bytes) {
    out += b.toString(16).padStart(2, "0");
  }
  return out;
}

/**
 * Constant-time byte-string compare. Workers runtime does not expose
 * `crypto.subtle.timingSafeEqual`, so we XOR every byte and OR-accumulate
 * into a single int. Returns `false` early only on length mismatch, which
 * is itself public information (header length is not secret).
 */
function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) {
    diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  }
  return diff === 0;
}

/** Decode a lower-case hex string to bytes, or return null on malformed input. */
function hexToBytes(hex: string): Uint8Array | null {
  if (hex.length === 0 || hex.length % 2 !== 0) return null;
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i += 1) {
    const hi = parseInt(hex[i * 2] ?? "", 16);
    const lo = parseInt(hex[i * 2 + 1] ?? "", 16);
    if (Number.isNaN(hi) || Number.isNaN(lo)) return null;
    out[i] = (hi << 4) | lo;
  }
  return out;
}

/**
 * Verify the `X-Hub-Signature-256` header. The header format is
 * `sha256=<hex>`; we HMAC the raw body with the shared secret and compare.
 *
 * All failures return false — caller should NOT leak the specific reason.
 */
export async function verifyWebhookSignature(
  rawBody: string,
  signatureHeader: string | null,
  secret: string,
): Promise<boolean> {
  if (!signatureHeader) return false;
  if (!signatureHeader.startsWith("sha256=")) return false;

  const providedHex = signatureHeader.slice("sha256=".length);
  const providedBytes = hexToBytes(providedHex);
  if (!providedBytes) return false;

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const macBuffer = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(rawBody),
  );
  const macBytes = new Uint8Array(macBuffer);

  return timingSafeEqual(macBytes, providedBytes);
}

/** Expose hex form of the computed MAC — handy for debugging/tests. */
export async function computeHmacHex(
  rawBody: string,
  secret: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const macBuffer = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(rawBody),
  );
  return bytesToHex(new Uint8Array(macBuffer));
}

// ---------------------------------------------------------------------------
// Zod schemas
// ---------------------------------------------------------------------------

const installationRef = z
  .object({ id: z.number().int().nonnegative() })
  .passthrough();

const userRef = z.object({ login: z.string().min(1) }).passthrough();

const repositoryRef = z
  .object({
    name: z.string().min(1),
    full_name: z.string().min(1),
    owner: userRef,
  })
  .passthrough();

const commitAuthor = z
  .object({
    name: z.string().optional(),
    email: z.string().optional(),
    username: z.string().optional(),
  })
  .passthrough();

const commit = z
  .object({
    id: z.string().min(1),
    message: z.string(),
    author: commitAuthor,
  })
  .passthrough();

export const pushEventSchema = z
  .object({
    installation: installationRef,
    repository: repositoryRef,
    sender: userRef,
    commits: z.array(commit),
  })
  .passthrough();

export const pullRequestEventSchema = z
  .object({
    action: z.string(),
    installation: installationRef,
    repository: repositoryRef,
    sender: userRef,
    pull_request: z
      .object({
        number: z.number().int(),
        merged: z.boolean(),
        user: userRef,
      })
      .passthrough(),
  })
  .passthrough();

export const issuesEventSchema = z
  .object({
    action: z.string(),
    installation: installationRef,
    repository: repositoryRef,
    sender: userRef,
    issue: z
      .object({
        number: z.number().int(),
        user: userRef,
      })
      .passthrough(),
  })
  .passthrough();

export type PushEvent = z.infer<typeof pushEventSchema>;
export type PullRequestEvent = z.infer<typeof pullRequestEventSchema>;
export type IssuesEvent = z.infer<typeof issuesEventSchema>;

// ---------------------------------------------------------------------------
// Event packer
// ---------------------------------------------------------------------------

export type EventKind = "push" | "pr_closed" | "issue_closed";

export interface EventDescriptor {
  readonly id: string;
  readonly kind: EventKind;
  readonly org: string;
  readonly repo: string;
  readonly actor: string;
  readonly author: string;
  readonly merged?: boolean;
  readonly delta: number;
  readonly at: string;
}

/** Target of a packed push: which device gets which descriptor. */
export interface PackedPush {
  readonly device: DeviceRow;
  readonly descriptor: EventDescriptor;
}

interface PackArgs {
  readonly eventName: string;
  readonly deliveryId: string;
  readonly rawEvent: unknown;
  readonly devices: readonly DeviceRow[];
  /** ISO8601 timestamp to stamp into the descriptor. Defaults to now. */
  readonly now?: string;
}

/**
 * Turn a validated GitHub event + a list of candidate devices into one
 * descriptor per *affected* device. A device is not affected (and is
 * therefore filtered out) when:
 *   - a push carries no commits authored by that device's github_login,
 *   - a closed PR/issue was closed by someone else (see `pushesForActor`), or
 *   - the event is a `push`/`pull_request`/`issues` action we don't handle.
 */
export function packDescriptorsForDevices(
  args: PackArgs,
): readonly PackedPush[] {
  const { eventName, deliveryId, rawEvent, devices } = args;
  const at = args.now ?? new Date().toISOString();

  if (eventName === "push") {
    const parsed = pushEventSchema.safeParse(rawEvent);
    if (!parsed.success) return [];
    const ev = parsed.data;
    const out: PackedPush[] = [];
    for (const device of devices) {
      const delta = countCommitsByLogin(ev, device.github_login);
      if (delta === 0) continue;
      out.push({
        device,
        descriptor: {
          id: deliveryId,
          kind: "push",
          org: ev.repository.owner.login,
          repo: ev.repository.full_name,
          actor: ev.sender.login,
          author: device.github_login,
          delta,
          at,
        },
      });
    }
    return out;
  }

  if (eventName === "pull_request") {
    const parsed = pullRequestEventSchema.safeParse(rawEvent);
    if (!parsed.success) return [];
    const ev = parsed.data;
    if (ev.action !== "closed") return [];
    const descriptor: EventDescriptor = {
      id: deliveryId,
      kind: "pr_closed",
      org: ev.repository.owner.login,
      repo: ev.repository.full_name,
      actor: ev.sender.login,
      author: ev.pull_request.user.login,
      merged: ev.pull_request.merged,
      delta: 1,
      at,
    };
    return pushesForActor(devices, descriptor);
  }

  if (eventName === "issues") {
    const parsed = issuesEventSchema.safeParse(rawEvent);
    if (!parsed.success) return [];
    const ev = parsed.data;
    if (ev.action !== "closed") return [];
    const descriptor: EventDescriptor = {
      id: deliveryId,
      kind: "issue_closed",
      org: ev.repository.owner.login,
      repo: ev.repository.full_name,
      actor: ev.sender.login,
      author: ev.issue.user.login,
      delta: 1,
      at,
    };
    return pushesForActor(devices, descriptor);
  }

  return [];
}

/**
 * One push per device signed in as the event's actor. A closed PR/issue counts
 * only for the person who closed it — the app drops `pr_closed`/`issue_closed`
 * unless `actor` is its own user — so nobody else's device is sent the payload.
 */
function pushesForActor(
  devices: readonly DeviceRow[],
  descriptor: EventDescriptor,
): readonly PackedPush[] {
  const actor = descriptor.actor.toLowerCase();
  return devices
    .filter((device) => device.github_login.toLowerCase() === actor)
    .map((device) => ({ device, descriptor }));
}

function countCommitsByLogin(ev: PushEvent, login: string): number {
  let n = 0;
  const target = login.toLowerCase();
  for (const c of ev.commits) {
    const username = c.author.username?.toLowerCase();
    if (username && username === target) {
      n += 1;
    }
  }
  return n;
}

/**
 * Extract `installation.id` from an arbitrary JSON object (the webhook body).
 * Returns null if missing or malformed; callers should reject as 400.
 */
export function extractInstallationId(raw: unknown): number | null {
  const schema = z
    .object({ installation: z.object({ id: z.number().int() }).passthrough() })
    .passthrough();
  const parsed = schema.safeParse(raw);
  if (!parsed.success) return null;
  return parsed.data.installation.id;
}
