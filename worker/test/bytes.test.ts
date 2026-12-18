import { describe, expect, it } from "vitest";

import { base64url, bytesEqual, hex, hexToBytes } from "../src/bytes";

const bytes = (...b: number[]) => new Uint8Array(b);

describe("hex", () => {
  it("writes two lower-case characters a byte", () => {
    expect(hex(bytes(0x00, 0x0f, 0xab, 0xff))).toBe("000fabff");
    expect(hex(bytes())).toBe("");
  });
});

describe("hexToBytes", () => {
  it("reads either case", () => {
    expect(hexToBytes("000fabFF")).toEqual(bytes(0x00, 0x0f, 0xab, 0xff));
  });

  it("round-trips hex", () => {
    const b = bytes(1, 2, 254, 255, 16);
    expect(hexToBytes(hex(b))).toEqual(b);
  });

  it.each(["", "a", "abc", "zz", "0x12", " 12", "12 ", "+1", "1g"])(
    "refuses %j",
    (text) => {
      expect(hexToBytes(text)).toBeNull();
    },
  );
});

describe("base64url", () => {
  it("uses - and _ and drops the padding", () => {
    // Standard base64 of these bytes is "+/8=".
    expect(base64url(bytes(0xfb, 0xff))).toBe("-_8");
    expect(base64url(bytes(0x66))).toBe("Zg");
    expect(base64url(bytes(0x66, 0x6f, 0x6f))).toBe("Zm9v");
    expect(base64url(bytes())).toBe("");
  });
});

describe("bytesEqual", () => {
  it("is true for the same bytes", () => {
    expect(bytesEqual(bytes(1, 2, 3), bytes(1, 2, 3))).toBe(true);
    expect(bytesEqual(bytes(), bytes())).toBe(true);
  });

  it("is false when any byte differs", () => {
    expect(bytesEqual(bytes(1, 2, 3), bytes(1, 2, 4))).toBe(false);
    expect(bytesEqual(bytes(0, 2, 3), bytes(1, 2, 3))).toBe(false);
  });

  it("is false for different lengths, without throwing", () => {
    expect(bytesEqual(bytes(1, 2), bytes(1, 2, 3))).toBe(false);
    expect(bytesEqual(bytes(), bytes(0))).toBe(false);
  });
});
