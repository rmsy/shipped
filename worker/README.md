# Shipped Worker

Near-stateless Cloudflare Worker that receives GitHub webhooks and relays the
commits that count to iOS devices as silent APNs pushes. The device decides the
lock itself. The Worker keeps only what it needs to deliver unlocks (see
"What the Worker keeps").

v1 is being built in steps. #89 replaced 0.1's one `devices` table with the v1
schema and linked accounts; #90 added device registration, the 7-day log's read
side and APNs routing by environment. Counting and sending pushes come in #91:
until then the webhook verifies and acks deliveries, sends nothing and writes
no log rows.

## Endpoints

Every route but the webhook needs App Check (`X-Firebase-AppCheck`). The
`/accounts`, `/device` and `/log` routes validate with the contract's schemas
and answer errors with the contract's error body (`contract/README.md`,
"Errors").

| Method | Path                    | Description                                                                                                                                                                                                                                             |
| ------ | ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| POST   | `/accounts/connect`     | Body `githubToken`, from Shipped's own sign-in. The Worker asks GitHub who it belongs to, which installations of the App it reaches and its verified emails, stores those and returns the account and a new link key. 422 if it reaches no installation |
| POST   | `/accounts/:id/refresh` | Body `githubToken`, link key in `Shipped-Link-Keys`. Updates the username, installations and email hashes. The token must be the same account's                                                                                                         |
| DELETE | `/accounts/:id`         | Link key in `Shipped-Link-Keys`. 204. Deletes every key, device link, installation, email hash and log row of the account at once                                                                                                                       |
| POST   | `/device/register`      | Body `deviceId`, `pushToken`, `environment`, `linkKeys`. One result per key, in order: `linked` with its account, or `refused` (`badLinkKey`, `needsReconnect`). The device's links become exactly the linked accounts. 10 a minute per device          |
| DELETE | `/device/:pushToken`    | 204, whether or not the token was registered. Removes the device and its links                                                                                                                                                                          |
| PUT    | `/device/state`         | Body `deviceId`, `pushMode`, optional `goalMetUntil` and `commitsLeft`, with a link key of one of the device's accounts. 204. Stored exactly as sent; nothing reads it until #93                                                                        |
| GET    | `/log`                  | Link keys in `Shipped-Link-Keys`, optional `?since=<asOf>`. The accounts' counted commits of the last 7 days (see "The 7-day log"). 30 a minute per set of keys                                                                                         |
| POST   | `/oauth/exchange`       | Shipped's sign-in: PKCE code → tokens, with the client secret added. GitHub's answer is passed back as is                                                                                                                                               |
| POST   | `/oauth/refresh`        | Shipped's sign-in: refresh token → new tokens                                                                                                                                                                                                           |
| POST   | `/github/webhook`       | HMAC-verified webhook. Acked; nothing is sent until #91                                                                                                                                                                                                 |

### Linked accounts and link keys

An account is GitHub's numeric user ID, never its username, which can change.
Connecting is the only way to link one, and it needs a fresh GitHub token that
GitHub vouches for. The token is used for that one request and not stored.

- **Link keys** are 256 random bits (base64url, 43 characters). The Worker
  returns each once and keeps only its SHA-256. Every comparison with a stored
  hash is constant-time.
- **More than one key per account.** Connecting an account that is already
  connected adds a key and keeps the others working, so a device whose iCloud
  Keychain is off can connect by itself without cutting off the others.
  Connecting also clears a "needs reconnecting" mark.
- **Removing deletes every key**, so a user who suspects a problem can cut off
  old devices. Connecting again after that issues a new key.
- **Installations are fixed by GitHub.** An account's installations are the ones
  GitHub lists for its token at connect or refresh. A link key can never add
  one. A token that reaches none is refused with `appNotInstalled`; if its
  account was already linked, it loses every installation and is marked
  `needsReconnect`, so repos it can no longer reach stop counting for it.
- **The account routes check the key before asking GitHub**, so they can't be
  used to test tokens, and an unknown account answers the same `badLinkKey` as a
  wrong key, so they don't reveal which accounts are connected.
- **Email hashes are keyed**: HMAC-SHA256 of the trimmed, lower-cased address,
  with the `EMAIL_HASH_KEY` secret, which the database never holds. Only
  verified addresses are kept. If GitHub won't list the emails (the App's Email
  addresses permission wasn't granted) or fails to, connect still succeeds and
  refresh keeps the hashes it had.

### Devices

A device is the app's own random `deviceId`, never a GitHub user. It hears the
commits of each account whose link key it presented at its last registration,
so a second device needs no GitHub sign-in: it registers with the keys iCloud
Keychain brought it.

- **Registering again replaces the device's links** with the accounts of this
  set of keys, and its push token and environment, keeping its state. A key
  that is unknown (or whose account was removed) is refused with `badLinkKey`,
  and one whose account needs reconnecting with `needsReconnect`; the others
  still link. If another device ID held the same push token (the app was
  reinstalled), that device is removed.
- **No good key, no change but unlinking.** A registration in which every key
  is refused only clears the device's links: it adds no device and takes no
  push token from another.
- **State** (`PUT /device/state`) needs a link key of an account the device is
  linked to, and answers `notFound` for a device that never registered.
- **Rate limits** use Cloudflare's rate limiting bindings (`REGISTER_RATE_LIMIT`
  and `LOG_RATE_LIMIT` in `wrangler.toml`). Over the limit, the answer is
  `rateLimited` with `retryAfter: 60`. The log has no device ID, so it is
  limited per set of keys, which a user's devices share.

### The 7-day log

`GET /log` answers one entry per commit for the accounts whose keys were valid
(all keys bad: `badLinkKey`), in the contract's log format and without
messages. A commit is in it if it arrived or landed in the last 7 days. Rows
for the same commit and several accounts are merged as the contract merges
commits: earliest times, highest weight, every account, and its co-authors.
With `since`, only rows written at or after it are sent; the device passes the
last answer's `asOf`. `asOf` is 5 minutes before the answer, because a writer
stamps `written_at` before its row is committed and visible: the overlap makes
the next catch-up ask for such a row again, and the device's merge makes the
repeats harmless.

The shield's button calls it from an extension with about 6 MB of memory. With
7 days of heavy use (500 commits, long repo and branch names) the answer is
about 120 KB of JSON, and about 7 KB gzipped (measured by `test/log.test.ts`;
Cloudflare compresses it for clients that accept gzip, as URLSession does). A
catch-up with `since` carries only what is new.

### APNs

Each device's pushes go to Apple's production or sandbox host by the
`environment` it registered with; there is no host setting. What Apple's
answer does to the device (`pushToDevice` in `src/apns.ts`):

| Answer                                                                           | The device                                                                                                   |
| -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| Taken                                                                            | Kept                                                                                                         |
| 410 (`Unregistered`, `ExpiredToken`)                                             | Removed with its links, unless it registered again after the time Apple gave                                 |
| 400 `BadDeviceToken`                                                             | Tried once on the other host. Taken there: kept and moved to that environment. Bad or 410 there too: removed |
| Anything else, including `DeviceTokenNotForTopic` (our bundle ID, not the token) | Kept                                                                                                         |

A removal applies only while the row still holds the token that was pushed to.

## What the Worker keeps

The schema is `migrations/0002_v1.sql`. Times are Unix seconds. Nothing here is
a GitHub token, a link key, an email address, a commit message, a filter or a
goal.

| Table                   | What it holds                                                                                                                   |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `accounts`              | GitHub user ID (the key), current username, state (`active` or `needsReconnect`). A removed account has no row                  |
| `link_keys`             | SHA-256 of each of the account's link keys                                                                                      |
| `account_emails`        | Keyed hashes of the account's verified emails, for matching co-authors                                                          |
| `account_installations` | The App installations GitHub confirmed the account can reach                                                                    |
| `devices`               | Device ID, push token, push environment, push mode, "goal met until", commits left                                              |
| `device_accounts`       | Which devices hear which accounts' commits                                                                                      |
| `commit_log`            | 7 days of counted commits, one row per commit and account: repo, branches, both arrival times, weight, squash, co-author or not |

The 0.1 `devices` rows are dropped by the migration, not kept.

## The GitHub App

The Worker's webhook is the Shipped GitHub App's (`shipped-earn-your-scroll`). Only
Isaac changes the App's settings. This is the App as its installation reported it
on December 16, 2026 (#84); what each delivery carries is in
[`docs/findings/github-events.md`](../docs/findings/github-events.md), and real
deliveries are in [`contract/fixtures/github/`](../contract/fixtures/github/).

| Permission                | Access    | Why                                                                                              |
| ------------------------- | --------- | ------------------------------------------------------------------------------------------------ |
| Contents                  | Read-only | To be sent `push` events and read a repo's commits                                               |
| Metadata                  | Read-only | Required by GitHub for every App                                                                 |
| Pull requests             | Read-only | Squash credit: to be sent `pull_request` events and read a merged PR's commits                   |
| Email addresses (account) | Read-only | To match co-authors to linked accounts by verified email. On, but not in the installation's list |
| Members (organization)    | Read-only | To learn when someone leaves an org. On, but not in the installation's list                      |

| Event                       | Why                                                                      |
| --------------------------- | ------------------------------------------------------------------------ |
| `push`                      | The commits that count                                                   |
| `pull_request`              | A squash merge's author and commit count (`closed` and merged)           |
| `member`                    | A collaborator removed from a repo loses access                          |
| `organization`              | `member_removed`: someone leaves an org                                  |
| `installation`              | Always sent. `created` and `deleted`: an account adds or removes the App |
| `installation_repositories` | Always sent. Repos added to or removed from the App's reach              |
| `github_app_authorization`  | Always sent. `revoked`: the user revokes the App's sign-in               |

The Installation target event is on too, though the installation doesn't list
it either. The Issues permission and event, left over from 0.1, are being removed
(December 16, 2026): v1 counts commits only.

## Schema & migrations

Schema lives in `migrations/` (Cloudflare's D1 migrations convention — one numbered
`.sql` file per change). Tests apply them automatically via `readD1Migrations` +
`applyD1Migrations` in `vitest.config.ts` and `test/apply-migrations.ts`. There is
no separate `schema.sql` — the migrations dir is the single source of truth for
DDL, both for tests and for `wrangler d1 migrations apply`.

To add a new migration:

```bash
pnpm --filter worker exec wrangler d1 migrations create shipped-devices <name>
```

## Local dev quickstart

```bash
pnpm install
pnpm --filter worker db:migrate:local       # wrangler d1 migrations apply (local)
pnpm --filter worker dev                     # wrangler dev
```

### Configuration

Non-secret config (`APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_BUNDLE_ID`,
`GITHUB_CLIENT_ID`, `FIREBASE_PROJECT_NUMBER`) lives in `wrangler.toml` under
`[vars]` and is committed, as are the two rate limiting bindings. Edit it
directly.

Only true secrets go through `wrangler secret put`:

```bash
pnpm --filter worker exec wrangler secret put GITHUB_WEBHOOK_SECRET
pnpm --filter worker exec wrangler secret put GITHUB_CLIENT_SECRET
pnpm --filter worker exec wrangler secret put APNS_AUTH_KEY_P8   # paste the full .p8 PEM, BEGIN/END lines included
pnpm --filter worker exec wrangler secret put EMAIL_HASH_KEY     # paste the output of: openssl rand -base64 32
```

`EMAIL_HASH_KEY` must be at least 32 characters; without it, connect and refresh
answer `internal`. Set it once per environment and keep it: changing it makes
every stored email hash unmatchable until each account refreshes.

Builds from Xcode register as `sandbox` and TestFlight and App Store builds as
`production`, so one Worker serves both; there is no APNs host to switch.

### Create the real D1 database

The `wrangler.toml` ships with a placeholder `database_id`. Create a real D1
and paste the returned id into `wrangler.toml`:

```bash
pnpm --filter worker exec wrangler d1 create shipped-devices
```

Then apply migrations against the remote DB:

```bash
pnpm --filter worker db:migrate:prod
```

### Tail logs

```bash
pnpm --filter worker exec wrangler tail
```

## Scripts

| Script             | What it does                          |
| ------------------ | ------------------------------------- |
| `pnpm dev`         | `wrangler dev` (local Miniflare loop) |
| `pnpm deploy:prod` | `wrangler deploy` to production       |
| `pnpm test`        | Vitest (Workers pool) with coverage   |
| `pnpm lint`        | `eslint .` (root config)              |
| `pnpm typecheck`   | `tsc --noEmit`                        |

> Note: `pnpm test` boots a local Miniflare/workerd process which binds to
> `127.0.0.1`. Run from a shell that can open loopback ports (most sandboxed
> CI runners are fine; locked-down sandboxes are not).

## Silent push payload

The contract's push payload (`contract/README.md`, "Push payload"). The Worker
sends it from #91.
