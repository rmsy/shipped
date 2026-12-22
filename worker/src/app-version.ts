/**
 * App versions (#375): which app is calling, and the oldest version the
 * Worker still supports, which it raises by itself.
 *
 * An app names itself in the Shipped-App-Version header. A released version's
 * row in `app_versions` keeps the last day it called. The daily job
 * (`raiseMinimum`) works out from those days and `contract/releases.json`
 * which released versions are still in use, and raises the stored minimum to
 * the oldest. Every answer to the app carries the minimum, and the app shows
 * "Update Shipped" when it is older (#376). The Worker itself refuses no
 * version. `README.md`, "App versions", has the rule and its guards.
 */

import type { Context, MiddlewareHandler } from "hono";

import releases from "../../contract/releases.json";
import type { AppCheckEnv } from "./app-check";
import type { Env } from "./env";
import { unixNow } from "./errors";

/** On every call from the app: its version and build, as `1.0 (42)`. */
export const APP_VERSION_HEADER = "Shipped-App-Version";
/** On every answer to the app, once there is a minimum: a version, as `1.0`. */
export const MINIMUM_VERSION_HEADER = "Shipped-Minimum-Version";

/** A version is in use while it has called within this many days. */
const IN_USE_DAYS = 30;
/** The minimum never passes the newest version this many days on the App Store. */
const ON_STORE_DAYS = 30;

/** How long an answer can be held for a slow read of the minimum, in ms. */
const MINIMUM_WAIT_MS = 500;
/** How long an isolate answers with the minimum it last read, in ms. */
const MINIMUM_KEPT_MS = 5 * 60 * 1000;
/** How long until it reads again after a read that failed or was slow. */
const MINIMUM_RETRY_MS = 10 * 1000;

/** An app version on the App Store. */
export interface Release {
  readonly version: string;
  /** The day it was released, UTC, as `YYYY-MM-DD`. */
  readonly released: string;
}

/** Every released version (`contract/releases.json`), oldest first. */
export const RELEASES: readonly Release[] = releases;

// ---------------------------------------------------------------------------
// Versions and days
// ---------------------------------------------------------------------------

/** One to three whole numbers, as Apple allows in a version and in a build. */
const NUMBERS = String.raw`(?:0|[1-9]\d{0,8})(?:\.(?:0|[1-9]\d{0,8})){0,2}`;
const APP_VERSION = new RegExp(`^(${NUMBERS}) \\(${NUMBERS}\\)$`);

/** The app that is calling, from its APP_VERSION_HEADER. */
export interface AppVersion {
  /** Its version alone, as `1.0`. */
  readonly version: string;
  /** The version and build, as the app sent them: `1.0 (42)`. */
  readonly full: string;
}

/** The header's app version, or null when it is missing or malformed. */
export function parseAppVersion(header: string | undefined): AppVersion | null {
  const [full, version] = header?.match(APP_VERSION) ?? [];
  return full && version ? { version, full } : null;
}

/** The version of the app that is calling, or null (before 1.0). */
export function callerVersion(c: Context): AppVersion | null {
  return parseAppVersion(c.req.header(APP_VERSION_HEADER));
}

/** Below, equal to or above 0 as `a` is older than, the same as or newer
 *  than `b`, number by number: 1.10 is above 1.9, and 1.0 is 1.0.0. */
export function compareVersions(a: string, b: string): number {
  const [x, y] = [a.split(".").map(Number), b.split(".").map(Number)];
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    const difference = (x[i] ?? 0) - (y[i] ?? 0);
    if (difference !== 0) return difference;
  }
  return 0;
}

/** The UTC day of a time in Unix seconds, as `YYYY-MM-DD`. Days in this form
 *  compare as text. */
export function utcDay(seconds: number): string {
  return new Date(seconds * 1000).toISOString().slice(0, 10);
}

function daysBefore(day: string, days: number): string {
  return utcDay(Date.parse(day) / 1000 - days * 24 * 60 * 60);
}

/** The same date a year earlier. February 29 gives a day that isn't there,
 *  which still sorts between February 28 and March 1. */
function yearBefore(day: string): string {
  return `${Number(day.slice(0, 4)) - 1}${day.slice(4)}`;
}

// ---------------------------------------------------------------------------
// The minimum
// ---------------------------------------------------------------------------

/** An app version and the last day it called. */
export interface SeenVersion {
  readonly version: string;
  readonly lastSeen: string;
}

/**
 * What the minimum should be on the day `today`, by the rule and guards in
 * README.md, "App versions". It stays `current` when no version is in use or
 * none has been out long enough. `releases` are oldest first.
 */
export function nextMinimum(inputs: {
  readonly releases: readonly Release[];
  readonly seen: readonly SeenVersion[];
  readonly current: string | null;
  readonly today: string;
}): string | null {
  const { releases, seen, current, today } = inputs;
  const seenSince = daysBefore(today, IN_USE_DAYS);
  const releasedSince = yearBefore(today);
  const onStoreSince = daysBefore(today, ON_STORE_DAYS);

  // One that was never seen counts as in use: its calls are noted only from
  // the deploy that lists it, so it may have callers all the same.
  const oldestInUse = releases.find(({ version, released }) => {
    const row = seen.find((s) => compareVersions(s.version, version) === 0);
    return (
      released >= releasedSince &&
      (row === undefined || row.lastSeen >= seenSince)
    );
  });
  const newestSettled = releases
    .filter((r) => r.released <= onStoreSince)
    .at(-1);
  if (oldestInUse === undefined || newestSettled === undefined) return current;

  const next =
    compareVersions(oldestInUse.version, newestSettled.version) < 0
      ? oldestInUse.version
      : newestSettled.version;
  return current !== null && compareVersions(next, current) <= 0
    ? current
    : next;
}

/** The daily job's part: raises the stored minimum when the rule says so. */
export async function raiseMinimum(
  db: D1Database,
  now: number,
  released: readonly Release[] = RELEASES,
): Promise<void> {
  const current = await storedMinimum(db);
  const { results: seen } = await db
    .prepare("SELECT version, last_seen AS lastSeen FROM app_versions")
    .all<SeenVersion>();
  const next = nextMinimum({
    releases: released,
    seen,
    current,
    today: utcDay(now),
  });
  if (next === null || next === current) return;
  await db
    .prepare(
      `INSERT INTO minimum_app_version (id, version, raised_at)
       VALUES (1, ?1, ?2)
       ON CONFLICT (id) DO UPDATE SET
         version = excluded.version, raised_at = excluded.raised_at`,
    )
    .bind(next, now)
    .run();
  console.log(
    `app version: minimum raised from ${current ?? "none"} to ${next}`,
  );
}

/** The minimum supported app version, or null while there is none. */
export function storedMinimum(db: D1Database): Promise<string | null> {
  return db
    .prepare("SELECT version FROM minimum_app_version WHERE id = 1")
    .first<string>("version");
}

// ---------------------------------------------------------------------------
// Every call from the app
// ---------------------------------------------------------------------------

/** The minimum an isolate last read, and until when it answers with it. */
interface KeptMinimum {
  readonly minimum: string | null;
  readonly until: number;
}
const NOT_READ: KeptMinimum = { minimum: null, until: 0 };
let kept = NOT_READ;

/** Test-only: forgets the minimum kept from an earlier test. */
export function _resetMinimumForTests(): void {
  kept = NOT_READ;
}

/**
 * The minimum for an answer, read once every MINIMUM_KEPT_MS, so that a call
 * costs no read of its own, App Check or not. While it can't be read, the
 * last one stands. Never rejects, and never takes longer than
 * MINIMUM_WAIT_MS.
 */
async function minimumForAnswers(db: D1Database): Promise<string | null> {
  if (keptIsFresh()) return kept.minimum;
  try {
    const minimum = await Promise.race([
      storedMinimum(db),
      new Promise<never>((_, reject) => {
        setTimeout(() => reject(new Error("too slow")), MINIMUM_WAIT_MS);
      }),
    ]);
    kept = { minimum, until: Date.now() + MINIMUM_KEPT_MS };
  } catch (err) {
    console.error("app version: minimum not read", err);
    // Another call may have read it in the meantime.
    if (!keptIsFresh()) {
      kept = { ...kept, until: Date.now() + MINIMUM_RETRY_MS };
    }
  }
  return kept.minimum;
}

function keptIsFresh(): boolean {
  return Date.now() < kept.until;
}

/**
 * Notes that `version` called on `day`, if it is a released one: one write a
 * day per version. The rule looks at no other, so there is a row per release
 * at most, under the version as `contract/releases.json` writes it.
 */
async function noteSeen(
  db: D1Database,
  version: string,
  day: string,
  released: readonly Release[],
): Promise<void> {
  const release = released.find(
    (r) => compareVersions(r.version, version) === 0,
  );
  if (release === undefined) return;
  await db
    .prepare(
      `INSERT INTO app_versions (version, last_seen) VALUES (?1, ?2)
       ON CONFLICT (version) DO UPDATE SET last_seen = excluded.last_seen
        WHERE last_seen < excluded.last_seen`,
    )
    .bind(release.version, day)
    .run();
}

/** Outside the routes that check App Check, so its result may not be there. */
interface AppVersionsEnv {
  Bindings: Env;
  Variables: Partial<AppCheckEnv["Variables"]>;
}

/**
 * The middleware for every route that answers the app: puts the minimum on
 * the answer, errors included, and notes the caller's version as seen today.
 * Only a caller whose App Check token was valid is noted, so that no one else
 * can keep a version in use. A read of the minimum runs alongside the route,
 * and the version is noted after the answer.
 */
export function appVersions(
  released: readonly Release[] = RELEASES,
): MiddlewareHandler<AppVersionsEnv> {
  return async (c, next) => {
    const minimumRead = minimumForAnswers(c.env.DB);
    await next();

    const caller = callerVersion(c);
    if (caller && c.get("appCheckAppId") !== undefined) {
      const today = utcDay(unixNow());
      c.executionCtx.waitUntil(
        noteSeen(c.env.DB, caller.version, today, released).catch(
          (err: unknown) => console.error("app version: not noted", err),
        ),
      );
    }
    const minimum = await minimumRead;
    if (minimum !== null) c.header(MINIMUM_VERSION_HEADER, minimum);
  };
}
