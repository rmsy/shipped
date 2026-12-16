import { describe, expect, it } from "vitest";
import type { z } from "zod";
import {
  APNS_MAX_BYTES,
  APS_MAX_BYTES,
  MESSAGE_LINE_MAX_BYTES,
  PUSH_MAX_COMMITS,
  PUSH_PAYLOAD_KEY,
  PUSH_PAYLOAD_MAX_BYTES,
  commitMessageLine,
  connectRequestSchema,
  connectResponseSchema,
  deviceStateRequestSchema,
  errorBodySchema,
  linkKeysHeader,
  logQuerySchema,
  logResponseSchema,
  messageLine,
  pushPayloadSchema,
  refreshRequestSchema,
  refreshResponseSchema,
  registerRequestSchema,
  registerResponseSchema,
  toCommitId,
  utf8Length,
  type Commit,
  type PushPayload,
} from "../src/contract";

declare global {
  interface ImportMeta {
    glob<T>(
      pattern: string,
      options: { eager: true; import: "default" },
    ): Record<string, T>;
  }
}

// Every JSON file under contract/fixtures/, keyed by its path.
const fixtures = import.meta.glob<unknown>(
  "../../contract/fixtures/**/*.json",
  {
    eager: true,
    import: "default",
  },
);

/** Each fixture folder and the schema its files follow. */
const schemas: Record<string, z.ZodType> = {
  "push-payload": pushPayloadSchema,
  "log-response": logResponseSchema,
  "connect-request": connectRequestSchema,
  "connect-response": connectResponseSchema,
  "refresh-request": refreshRequestSchema,
  "refresh-response": refreshResponseSchema,
  "register-request": registerRequestSchema,
  "register-response": registerResponseSchema,
  "device-state-request": deviceStateRequestSchema,
  "error-body": errorBodySchema,
};

/** GitHub's own deliveries (#84): not one of our formats. */
const GITHUB_FOLDER = "github";

function folderOf(path: string): string {
  const rest = path.split("contract/fixtures/")[1] ?? "";
  return rest.split("/")[0] ?? "";
}

const ours = Object.entries(fixtures).filter(
  ([path]) => folderOf(path) !== GITHUB_FOLDER,
);

describe("contract fixtures", () => {
  it("every folder is a known format, and every format has a fixture", () => {
    const folders = new Set(ours.map(([path]) => folderOf(path)));
    expect([...folders].sort()).toEqual(Object.keys(schemas).sort());
  });

  it.each(ours)(
    "%s decodes and encodes back to the same JSON",
    (path, json) => {
      const schema = schemas[folderOf(path)];
      expect(schema).toBeDefined();
      const parsed: unknown = schema?.parse(json);
      expect(JSON.parse(JSON.stringify(parsed))).toEqual(json);
    },
  );
});

const T0 = 1797350531;

function commit(i: number, overrides: Partial<Commit> = {}): Commit {
  return {
    id: i.toString(16).padStart(12, "0"),
    repo: "rmsy/shipped",
    branch: "main",
    defaultBranch: "main",
    receivedAt: T0 + i,
    landedAt: T0 + i,
    weight: 1,
    squash: false,
    accounts: [406387],
    coAuthors: [],
    message: "Ship it",
    ...overrides,
  };
}

/**
 * The biggest `aps` allowed: a visible alert whose text is multi-byte (3
 * bytes a character), as long as APS_MAX_BYTES allows.
 */
function biggestAps(): Record<string, unknown> {
  const alert = { title: "日".repeat(20), body: "" };
  const aps = {
    alert,
    "mutable-content": 1,
    sound: "default",
    "thread-id": "shipped-today",
    "relevance-score": 1,
    "interruption-level": "active",
  };
  while (utf8Length(JSON.stringify(aps)) + 3 <= APS_MAX_BYTES) {
    alert.body += "日";
  }
  return aps;
}

/** The whole notification as APNs gets it, with the biggest `aps`. */
function notification(payload: PushPayload): string {
  const aps = biggestAps();
  expect(utf8Length(JSON.stringify(aps))).toBeGreaterThan(APS_MAX_BYTES - 3);
  return JSON.stringify({ aps, [PUSH_PAYLOAD_KEY]: payload });
}

/** A payload whose JSON is exactly `bytes` long, padded in the last message. */
function payloadOfSize(bytes: number): PushPayload {
  const base: PushPayload = { v: 1, commits: [], more: true };
  // As many small commits as fit, then pad them to the exact size.
  while (base.commits.length < PUSH_MAX_COMMITS) {
    base.commits.push(commit(base.commits.length, { message: "m" }));
    if (utf8Length(JSON.stringify(base)) > bytes) {
      base.commits.pop();
      break;
    }
  }
  const short = bytes - utf8Length(JSON.stringify(base));
  // Spread the padding over the messages, each at most the cap.
  let left = short;
  for (const c of base.commits) {
    const add = Math.min(left, MESSAGE_LINE_MAX_BYTES - 1);
    c.message = "m".repeat(1 + add);
    left -= add;
  }
  if (left > 0) {
    // Messages are full: lengthen the repo names instead.
    for (const c of base.commits) {
      const add = Math.min(left, 100);
      c.repo = `rmsy/${"r".repeat(7 + add)}`;
      left -= add;
    }
  }
  expect(utf8Length(JSON.stringify(base))).toBe(bytes);
  return base;
}

describe("push payload size", () => {
  it("a payload at the size cap fits Apple's 4 KB with the biggest aps", () => {
    const payload = payloadOfSize(PUSH_PAYLOAD_MAX_BYTES);
    expect(pushPayloadSchema.safeParse(payload).success).toBe(true);
    expect(utf8Length(notification(payload))).toBeLessThanOrEqual(
      APNS_MAX_BYTES,
    );
  });

  it("a payload one byte over the cap is refused", () => {
    const payload = payloadOfSize(PUSH_PAYLOAD_MAX_BYTES + 1);
    expect(pushPayloadSchema.safeParse(payload).success).toBe(false);
  });

  it("more than the most commits is refused, however small", () => {
    const payload: PushPayload = {
      v: 1,
      commits: Array.from({ length: PUSH_MAX_COMMITS + 1 }, (_, i) =>
        commit(i, { message: "m" }),
      ),
      more: false,
    };
    expect(pushPayloadSchema.safeParse(payload).success).toBe(false);
  });
});

describe("push payload validation", () => {
  const ok: PushPayload = { v: 1, commits: [commit(1)], more: false };

  it("accepts a well-formed payload and ignores unknown keys", () => {
    const parsed = pushPayloadSchema.parse({ ...ok, later: "a newer field" });
    expect(parsed).toEqual(ok);
  });

  it("accepts co-authors who are among its accounts", () => {
    const c = commit(1, { accounts: [406387, 9100231], coAuthors: [9100231] });
    expect(pushPayloadSchema.parse({ ...ok, commits: [c] })).toEqual({
      ...ok,
      commits: [c],
    });
  });

  it("accepts an owner with an underscore and a long branch", () => {
    const c = commit(1, {
      repo: "mona_octo/side-project",
      branch: "b".repeat(300),
    });
    expect(pushPayloadSchema.safeParse({ ...ok, commits: [c] }).success).toBe(
      true,
    );
  });

  it.each([
    ["an unknown version", { ...ok, v: 2 }],
    [
      "a full SHA as the commit ID",
      { ...ok, commits: [commit(1, { id: "a".repeat(40) })] },
    ],
    [
      "an upper-case commit ID",
      { ...ok, commits: [commit(1, { id: "ABCDEF012345" })] },
    ],
    ["a weight of zero", { ...ok, commits: [commit(1, { weight: 0 })] }],
    ["no accounts", { ...ok, commits: [commit(1, { accounts: [] })] }],
    [
      "a co-author who is not one of its accounts",
      { ...ok, commits: [commit(1, { coAuthors: [9100231] })] },
    ],
    [
      "no co-author list",
      { ...ok, commits: [{ ...commit(1), coAuthors: undefined }] },
    ],
    [
      "a fractional time",
      { ...ok, commits: [commit(1, { receivedAt: T0 + 0.5 })] },
    ],
    [
      "null for an optional field",
      { ...ok, commits: [{ ...commit(1), landedAt: null }] },
    ],
    [
      "a two-line message",
      { ...ok, commits: [commit(1, { message: "a\nb" })] },
    ],
    [
      "a message over the cap",
      {
        ...ok,
        commits: [
          commit(1, { message: "m".repeat(MESSAGE_LINE_MAX_BYTES + 1) }),
        ],
      },
    ],
    [
      "a repo without an owner",
      { ...ok, commits: [commit(1, { repo: "shipped" })] },
    ],
    ["an empty message", { ...ok, commits: [commit(1, { message: "" })] }],
    [
      "an unknown account state",
      { ...ok, accounts: [{ id: 1, login: "a", state: "gone" }] },
    ],
    [
      "too many uncounted emails",
      {
        ...ok,
        uncounted: { account: 1, count: 4, emails: ["a", "b", "c", "d"] },
      },
    ],
  ])("refuses %s", (_name, payload) => {
    expect(pushPayloadSchema.safeParse(payload).success).toBe(false);
  });
});

describe("other formats", () => {
  it("refuses a log commit whose co-author is not one of its accounts", () => {
    const { message: _message, ...row } = commit(1, { coAuthors: [9100231] });
    const body = { v: 1, asOf: T0, commits: [row], accounts: [] };
    expect(logResponseSchema.safeParse(body).success).toBe(false);
    const fixed = { ...row, accounts: [406387, 9100231] };
    expect(
      logResponseSchema.safeParse({ ...body, commits: [fixed] }).success,
    ).toBe(true);
  });

  it("refuses a register result with an unknown status", () => {
    const body = { results: [{ status: "maybe", code: "badLinkKey" }] };
    expect(registerResponseSchema.safeParse(body).success).toBe(false);
  });

  it("refuses an unknown error code", () => {
    expect(errorBodySchema.safeParse({ code: "teapot" }).success).toBe(false);
  });

  it("refuses a register request with no link keys", () => {
    const body = {
      deviceId: "6F1C2B9E-3D4A-4E5F-8A7B-1C2D3E4F5A6B",
      pushToken: "ab".repeat(32),
      environment: "sandbox",
      linkKeys: [],
    };
    expect(registerRequestSchema.safeParse(body).success).toBe(false);
  });

  it("reads the log's since from the query string", () => {
    expect(logQuerySchema.parse({ since: "1797350531" })).toEqual({
      since: 1797350531,
    });
    expect(logQuerySchema.parse({})).toEqual({});
    expect(logQuerySchema.safeParse({ since: "yesterday" }).success).toBe(
      false,
    );
  });

  it("reads link keys from their header", () => {
    const a = "a".repeat(43);
    const b = "B-_".repeat(14) + "c";
    expect(linkKeysHeader.parse(`${a}, ${b}`)).toEqual([a, b]);
    expect(linkKeysHeader.safeParse("").success).toBe(false);
    expect(linkKeysHeader.safeParse("short").success).toBe(false);
  });
});

describe("toCommitId", () => {
  it("keeps the first 12 characters of a SHA, lower case", () => {
    expect(toCommitId("3F9A1C07BE42d1e0c5f6a7b8c9d0e1f2a3b4c5d6")).toBe(
      "3f9a1c07be42",
    );
  });
});

describe("messageLine", () => {
  it("keeps the first line, trimmed", () => {
    expect(messageLine("  Fix the build \n\nLonger body")).toBe(
      "Fix the build",
    );
    expect(messageLine("Windows line\r\nbody")).toBe("Windows line");
  });

  it("cuts to the cap without splitting a character", () => {
    const line = messageLine("é".repeat(80)) ?? ""; // 2 bytes each
    expect(utf8Length(line)).toBe(MESSAGE_LINE_MAX_BYTES);
    const emoji = messageLine(`${"a".repeat(98)}🚀`); // the rocket is 4 bytes
    expect(emoji).toBe("a".repeat(98));
  });

  it("splits on every kind of line break", () => {
    expect(messageLine("Old Mac\rbody")).toBe("Old Mac");
    expect(messageLine("Separator\u2028body")).toBe("Separator");
  });

  it("leaves a blank first line out", () => {
    expect(messageLine("")).toBeUndefined();
    expect(messageLine("   \nReal subject")).toBeUndefined();
  });

  it("always gives a line the schema accepts", () => {
    for (const message of [
      "a\rb",
      "x".repeat(300),
      "é".repeat(90),
      "ok\u2029no",
    ]) {
      const line = messageLine(message);
      expect(commitMessageLine.safeParse(line).success).toBe(true);
    }
  });
});
