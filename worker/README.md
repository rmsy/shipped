# Shipped Worker

Near-stateless Cloudflare Worker that receives GitHub webhooks and relays the
commits that count to iOS devices as silent APNs pushes. The device decides the
lock itself. The Worker keeps only what it needs to deliver unlocks (see
"What the Worker keeps").

v1 was built in steps. #89 replaced 0.1's one `devices` table with the v1
schema and linked accounts; #90 added device registration, the 7-day log's read
side and APNs routing by environment; #91 counts the commits GitHub reports,
writes them to the log and pushes them to devices (see "Counting"); #92 drops
links when access ends and marks accounts that need reconnecting (see "Lost
access").

## Endpoints

Every route but the webhook and `/health` needs App Check
(`X-Firebase-AppCheck`), checked by the one middleware in `src/app-check.ts`.
Every error the Worker makes for the app, App Check failures and unknown routes
included, is the contract's error body (`contract/README.md`, "Errors"; `contractError` in
`src/errors.ts`). The `/accounts`, `/device` and `/log` routes validate with
the contract's schemas, through the one `parseBody` and `parseLinkKeys` in
`src/errors.ts`. The `/oauth` routes pass GitHub's own answer back as
is; only the Worker's errors there (a bad body, App Check, GitHub unreachable)
use the contract's body. The webhook answers GitHub in its own small shape.

| Method | Path                    | Description                                                                                                                                                                                                                                                                                                                                                                                                          |
| ------ | ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| POST   | `/accounts/connect`     | Body `githubToken`, from Shipped's sign-in, and optionally the device's link keys in `Shipped-Link-Keys`. The Worker asks GitHub whether Shipped's App issued it and whose it is, then which App installations it reaches and its verified emails, stores those and returns the account and a new link key, unless any key sent is already the account's. 422 if it reaches no installation. 10 a minute per network |
| POST   | `/accounts/:id/refresh` | Body `githubToken`, link key in `Shipped-Link-Keys`. Updates the username, installations and email hashes. The token must be the same account's                                                                                                                                                                                                                                                                      |
| DELETE | `/accounts/:id`         | Link key in `Shipped-Link-Keys`. 204. Deletes every key, device link, installation, email hash and log row of the account at once                                                                                                                                                                                                                                                                                    |
| POST   | `/device/register`      | Body `deviceId`, `pushToken`, `environment`, `linkKeys`. One result per key, in order: `linked` with its account, or `refused` (`badLinkKey`, `needsReconnect`, `appNotInstalled`). The device's links become exactly the linked accounts. 10 a minute per device                                                                                                                                                    |
| DELETE | `/device/:pushToken`    | 204, whether or not the token was registered. Removes the device and its links                                                                                                                                                                                                                                                                                                                                       |
| PUT    | `/device/state`         | Body `deviceId`, `pushMode`, optional `goalMetUntil` and `commitsLeft`, with a link key of one of the device's accounts. 204. Stored exactly as sent; nothing reads it until #93                                                                                                                                                                                                                                     |
| GET    | `/log`                  | Link keys in `Shipped-Link-Keys`, optional `?since=<asOf>`. The accounts' counted commits of the last 7 days (see "The 7-day log"). 30 a minute per set of keys                                                                                                                                                                                                                                                      |
| POST   | `/oauth/exchange`       | Shipped's sign-in: PKCE code → tokens, with the client secret added. GitHub's answer is passed back as is                                                                                                                                                                                                                                                                                                            |
| POST   | `/oauth/refresh`        | Shipped's sign-in: refresh token → new tokens                                                                                                                                                                                                                                                                                                                                                                        |
| GET    | `/health`               | No App Check. `version`, the running version's ID, `migration`, the file name of the newest migration applied to the database, and `minimumAppVersion` (see "App versions"), each of the last two `null` while there is none. Nothing else. A deploy checks itself with it (see "The smoke script")                                                                                                                  |
| POST   | `/github/webhook`       | HMAC-verified webhook. Counts `push` and merged `pull_request` deliveries, writes the 7-day log and pushes to devices (see "Counting"). Acts on lost access (see "Lost access"). Anything else is acked and ignored                                                                                                                                                                                                  |

### Linked accounts and link keys

An account is GitHub's numeric user ID, never its username, which can change.
Connecting is the only way to link one, and it needs a fresh GitHub token that
GitHub vouches for. The token is used for that one request and not stored.

- **Only a token Shipped's App issued** (#388). Before anything else, connect
  and refresh check the token with GitHub's
  [`POST /applications/{client_id}/token`](https://docs.github.com/en/rest/apps/oauth-applications#check-a-token),
  signed with `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET`. The account is the
  user that answer names. A 404 or 422 (another App's token, or an expired,
  revoked or made-up one) is `githubTokenInvalid`; nothing more is asked and
  nothing changes. `GET /user` would answer for any App's token, and
  `GET /user/installations` would list that App's installations. Any other
  failure is `githubUnreachable`, a 401 included: that one means the Worker's
  own client ID or secret is wrong, not the token.
- **Link keys** are 256 random bits (base64url, 43 characters). The Worker
  returns each once and keeps only its SHA-256. Every comparison with a stored
  hash is constant-time.
- **More than one key per account.** Connecting an account that is already
  connected adds a key and keeps the others working, so a device whose iCloud
  Keychain is off can connect by itself without cutting off the others.
  Connecting also clears a "needs reconnecting" mark.
- **No key that nobody holds** (#317). Connect may carry the keys the device
  already holds. If one of them is a key of the account the token belongs to,
  no key is added and the answer has none: the device keeps its own. The keys
  are only compared with that account's, so a key never picks the account or
  reaches another one; the token does. The key is added in the same batch as
  the account's row, guarded by that check, so a removal in between still
  leaves the account a key.
- **Removing deletes every key**, so a user who suspects a problem can cut off
  old devices. Connecting again after that issues a new key.
- **Installations are fixed by GitHub.** An account's installations are the ones
  GitHub lists for its token at connect or refresh. A link key can never add
  one. A token that reaches none is refused with `appNotInstalled`; if its
  account was already linked, it loses every installation and is marked
  `needsReconnect`, so repos it can no longer reach stop counting for it.
- **An account with no installation reads as `appNotInstalled`.** The
  database keeps only `active` and `needsReconnect`; one marked
  `needsReconnect` with no installation left is sent to devices as
  `appNotInstalled` (registration, the log and lost-access pushes), so the
  app offers Connect GitHub and doesn't lock, rather than asking to reconnect
  an account that has nothing to reconnect to.
- **The account routes check the key before asking GitHub**, so they can't be
  used to test tokens, and an unknown account answers the same `badLinkKey` as a
  wrong key, so they don't reveal which accounts are connected.
- **Connect is rate limited** (#460), before GitHub is asked: each one spends a
  token check from the quota GitHub gives the App (5,000 an hour, going by its
  docs for apps' client ID and secret), which every connect and refresh shares.
  The limit is 10 a minute (`CONNECT_RATE_LIMIT`) per network the call came
  from, because a connect names no device and its token is unproven: the IPv4
  address Cloudflare gives in `CF-Connecting-IP`, or an IPv6 address's first 56
  bits, since a home line is often given all the addresses under them. That
  leaves room for people who share an address. Cloudflare counts per location
  and approximately, so it slows a caller on one network, not one with many.
  The address is neither stored nor logged. Refresh needs a link key before it
  asks GitHub and has no limit yet (#491).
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
  one whose account needs reconnecting with `needsReconnect`, and one whose
  account has no installation left with `appNotInstalled`; the others
  still link. If another device ID held the same push token (the app was
  reinstalled), that device is removed.
- **No good key, no change.** A registration in which every key is refused
  changes nothing: it adds no device, takes no push token from another and
  clears no links.
- **State** (`PUT /device/state`) needs a link key of an account the device is
  linked to, and answers `notFound` for a device that never registered.
- **Rate limits** use Cloudflare's rate limiting bindings (`REGISTER_RATE_LIMIT`,
  `LOG_RATE_LIMIT` and `CONNECT_RATE_LIMIT` in `wrangler.toml`). Over the
  limit, the answer is `rateLimited` with `retryAfter: 60`. The log has no
  device ID, so it is limited per set of keys, which a user's devices share.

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

### Counting

The webhook turns each push into counted commits, worked out once here by one
rule (`src/counting.ts`), written to the 7-day log (`src/log.ts`) and sent to
every device linked to an account whose rows the push changed
(`src/github.ts`, `src/payload.ts`). The push and the log carry the same
records: a push sends each commit as the log holds it after the write, so a
catch-up never disagrees with it.

- **The signature comes first.** `X-Hub-Signature-256` is checked in constant
  time over the raw body before anything is read; a bad or missing one is 401. A signed body that fails its Zod schema is 400.
- **Received at** is stamped once, when the delivery arrives, and is every
  counted commit's `receivedAt` in the log and in every device's push.
- **Who a commit counts for**: its author and each account named in a
  `Co-authored-by` line (anywhere in the message, in any case), among the
  linked accounts whose installations include the push's installation. An
  account that is both is the author; the others are listed in the record's
  `coAuthors`. Accounts are matched by GitHub's numeric ID wherever GitHub
  gives one: a no-reply address (`ID+login@users.noreply.github.com`) carries
  it, and so does the push's `sender` when its username is the author's. Other
  addresses are hashed with `EMAIL_HASH_KEY` and compared with the accounts'
  stored hashes. Only then is a username compared with the one the account
  had at its last connect or refresh, so a renamed account still matches by
  ID or email.
- **Branches.** Each record carries its branch and the repo's default branch.
  A commit GitHub marks `distinct: false` is not counted again on another
  branch. On the default branch it is sent again with `landedAt`, keeping the
  `receivedAt` and branch of its first arrival from the log, so "Default
  branch only" counts it on the day it landed. If the log no longer has its
  first arrival (it was more than 7 days ago, or before the account was
  linked), it arrives with both times now.
- **Squash merges** (from what #84 found). A push names no pull request, so a
  merged `pull_request` delivery of more than one commit into the default
  branch, opened by a linked account that can hear the repo, is matched to the
  push by its `merge_commit_sha`. When that commit is the only new commit of a
  push to the default branch, its weight becomes the pull request's commit
  count, `squash` is set, and the pull request's author is among its accounts,
  as an author.
  - **Pull request first** (as recorded): it is kept as a pending row of the
    log (`received_at` 0, outside every read, see `PENDING_SQUASH`) until the
    push. A push that brings the commit alone completes it; any other push of
    it deletes it.
  - **Push first**: the commit counts with weight 1. When the pull request
    arrives, every row of the commit is raised and the record is sent again;
    devices keep the higher weight. The log keeps no record of a push, so
    "brought alone" is read from it: the commit arrived first on the default
    branch and no other commit in the repo has a row from the same arrival. A
    merge commit or rebase whose other commits count for no linked account
    reads as alone, and so gets the pull request's weight.
  - Both are single batches, so a pull request and its push arriving at the
    same moment still meet.
  - **Only the pull request's repo** (#416). A commit ID is 12 characters, so
    a commit in another repo can share it. Matching, the pending row and its
    deletion, the raise and the spread all look only at rows of the pull
    request's repo (by name, any case), so the other commit's rows are never
    changed or sent by it. The log holds one row per account and ID, though:
    when the author already has a row of the ID in another repo, that row is
    left alone and the pull request credits no one, and a push that writes a
    row for an account replaces that account's pending row in any repo.
- **Commits that didn't count**: when the pusher is a linked account and a new
  commit's author email matches no GitHub account (the push names no username
  for it), the pusher's devices are told how many, with up to three of the
  emails. The emails are not stored or logged.
- **Nothing counts** for a push by a bot (`sender.type` `Bot`, or a name
  ending in `[bot]`), a deleted branch, a tag, or a push with no commits,
  which is what a force push that only drops commits sends. A force push that
  rewrites commits brings new commit IDs: they count again under "Any branch",
  which is accepted.
- **The merge queue is the one bot that counts** (Isaac, December 18, 2026).
  Its push to the default branch (`sender` `github-merge-queue[bot]`) is
  counted like a person's: each commit for its own author and co-authors. Its
  pushes to its own `gh-readonly-queue/…` branches count nothing, so on the
  default branch its commits are `distinct: false`. One already logged from a
  person's branch push lands; one the log doesn't have (a squash or rebase made
  by the queue) arrives with both times now. A queue push of one commit is a
  squash candidate like any new commit alone on the default branch. A queue
  batch of several pull requests lands them in one push, so a squash among them
  always keeps weight 1, in either order: the push can't tell squashes from
  merge commits or rebases, whose pull request weight would count twice.
- **The push**: one silent push per device, holding every commit of which
  the delivery wrote or changed a row of an account the device hears, and the
  notice if it hears the pusher. A row the delivery left as it was (the log
  already had it, or it is another account's commit whose ID starts the same)
  sends nothing, so a device hears of a delivery only when its own log
  changed, as a catch-up with `since` would (#417). The write answers which
  rows it inserted or changed (`RETURNING`), so a row another delivery wrote
  in the same second is not taken for this one's. Each commit is merged from
  the log rows of the device's own accounts only, as `GET /log` merges them,
  so its repo, branches, times, weight, `accounts` and `coAuthors` are what
  those rows say. Another account's row of the same commit ID can name a
  repo the device doesn't hear: the same commit pushed elsewhere, or another
  commit whose SHA starts the same (#392).
  Commits are added in the push's order until the next would take the payload
  over the contract's 3,584 bytes or 20 commits; then `more` tells the device
  to catch up from the log. A push that tells devices of changed accounts (see
  "Lost access") is measured the same way, accounts first; one left out also
  sets `more`, and the log's answer carries each account's state. The first line of each message (at most 100 bytes)
  is passed through and never written to the database or to logs. It goes
  only to devices that hear an account the push brought the commit for (the
  accounts it counted for, and a squash merge's pull request author).
- **Order of work**: the log is written before the webhook answers, so a
  failure is a 500 that GitHub shows on the delivery and can redeliver. The
  pushes go out after the answer (`waitUntil`). A redelivery is harmless: the
  log keeps the earliest times, so one whose first try was written changes no
  row and sends only its notice, and devices merge a commit they already have.
  A failed write is one batch, rolled back, so its redelivery sends as the
  first try would have.

### Lost access

When GitHub says an account can no longer read what Shipped sends it, the
webhook takes away what it lost (`src/access.ts`). Counting only considers
accounts whose installations include the push's, co-authors included, so an
account that loses an installation hears nothing more from it.

| Delivery                              | What changes                                                                    |
| ------------------------------------- | ------------------------------------------------------------------------------- |
| `github_app_authorization` `revoked`  | The account (`sender`) is marked `needsReconnect`. Its installations stay       |
| `installation` `deleted` or `suspend` | The installation is removed from every account that had it                      |
| `organization` `member_removed`       | The member (`membership.user`) loses the org's installation                     |
| `member` `removed`                    | The collaborator (`member`) loses the installation of the repo's owner          |
| `installation_repositories` `removed` | Nothing. GitHub stops sending pushes from those repos, so they count for nobody |

- **An account left with no installation** is marked `needsReconnect`, as
  connect and refresh do when the token reaches none, and its devices hear it
  as `appNotInstalled`. An account already revoked is told again when it
  loses its last installation, since what its devices show changes.
- **Its devices are told.** Each account whose state changed goes, in the
  contract's push payload (`accounts`, with no commits), to every device
  linked to it, each device getting only the accounts it hears. A device that
  missed the push learns the state when it next registers: its key for that
  account is refused with `needsReconnect` or `appNotInstalled`.
- **Reconnecting clears the mark.** Connect and refresh set the account
  `active` again and replace its installations with the ones GitHub lists for
  the token, so an installation dropped here comes back if the account can
  still reach it.
- **Nothing else changes.** The device links stay, so a reconnected account
  is heard again without registering, and past commits stay in the log. A
  revoked account keeps its installations, so its commits still count and
  reach the devices linked to it until one of them registers again.
- **Losing one repo of an owner** takes away that owner's whole installation
  for the account, since the Worker doesn't keep repo lists. The next refresh
  puts it back if the account still reaches other repos there.
- **A late or redelivered delivery** is applied when it arrives: these
  deliveries carry no time of the change to compare with the account's last
  connect or refresh. One that comes after a reconnect undoes it until the
  next refresh.

What the App doesn't hear about, and what covers it instead: the refresh
(`POST /accounts/:id/refresh`, #102), which the device that holds the
account's GitHub token runs about daily. It replaces the account's
installations with the ones GitHub lists for the token now.

- **Access lost through a team** (removed from a team, or a team losing a
  repo): GitHub sends `membership` or `team` events, which the App doesn't
  subscribe to.
- **A repo made private** (`repository` events, not subscribed).
- **Access lost where Shipped isn't installed**: no event comes, and no push
  from there reaches the Worker either.
- **An installation unsuspended**: nothing is put back until the next connect
  or refresh.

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

### App versions

The Worker learns which app versions still call it, keeps the oldest one it supports as a minimum, raises that minimum by itself and tells every app what it is (`src/app-version.ts`, #375).
The app shows "Update Shipped" below the minimum (#376); the Worker refuses no version.
The two headers are in `contract/README.md`, "Calls".

- **Versions seen.** A call whose App Check token is valid and whose `Shipped-App-Version` names a version in `contract/releases.json` puts that version in `app_versions` with today's date (UTC): one write a day per version.
  No other version, such as TestFlight's, is stored, since the rule looks only at released ones.
  It counts versions, not people: no device, account or address is with it.
  A missing or malformed header is "before 1.0" and notes nothing, so builds from before the header are never measured.

- **Per device.** `POST /device/register` also keeps the version and build on the device's row (`app_version`, `NULL` for before 1.0), so a later release can send each device a push payload it reads.
  It is written apart from the registration, which succeeds even when that write fails (logged as `app version: not kept`).

- **The rule.** The daily job sets the minimum to the oldest version in `contract/releases.json` that is still in use: it called in the last 30 days and was released no more than 12 months ago.
  The release dates are built into the Worker, so a new line there counts from the next deploy, and so do that version's calls.
  Until its first call after that, a version counts as in use, so listing it late can't raise the minimum past the people on it.

- **The guards.** The minimum is never lowered.
  It never passes the newest version that has been on the App Store for 30 days, so nobody is told to update to a version that has only just come out.
  When no released version is in use, or none has been out for 30 days, it stays as it was.

- **Where a raise shows.** The daily job logs `app version: minimum raised from 1.0 to 1.1`, `/health` answers `minimumAppVersion`, and `minimum_app_version` keeps when it was raised.

- **On answers.** Every answer to the app carries `Shipped-Minimum-Version` once there is a minimum, errors included; the webhook's answers and `/health` don't.
  Each running copy of the Worker reads it at most every five minutes, so a raise takes that long to reach every answer.
  When it can't be read within half a second (logged as `app version: minimum not read`), the answer goes out with the last one read, or without the header if there is none.

## What the Worker keeps

The schema is `migrations/0002_v1.sql`, plus an index in
`migrations/0003_commit_log_commit_id.sql` and app versions in
`migrations/0004_app_versions.sql`. Times are Unix seconds. Nothing
here is a GitHub token, a link key, an email address, a commit message, a
filter or a goal.

| Table                   | What it holds                                                                                                                                                                                |
| ----------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `accounts`              | GitHub user ID (the key), current username, state (`active` or `needsReconnect`). A removed account has no row                                                                               |
| `link_keys`             | SHA-256 of each of the account's link keys                                                                                                                                                   |
| `account_emails`        | Keyed hashes of the account's verified emails, for matching co-authors                                                                                                                       |
| `account_installations` | The App installations GitHub confirmed the account can reach                                                                                                                                 |
| `devices`               | Device ID, push token, push environment, push mode, "goal met until", commits left, app version and build                                                                                    |
| `device_accounts`       | Which devices hear which accounts' commits                                                                                                                                                   |
| `commit_log`            | 7 days of counted commits, one row per commit and account: repo, branches, both arrival times, weight, squash, co-author or not. Also a merged pull request's pending squash, until its push |
| `app_versions`          | Each released app version that has called, and the last day it did (see "App versions")                                                                                                      |
| `minimum_app_version`   | The minimum supported app version and when it was raised                                                                                                                                     |

The 0.1 `devices` rows are dropped by the migration, not kept.

`commit_log` is indexed by commit ID as well as by its key (account and commit
ID), so the webhook finds a commit's rows for every account without reading the
whole log (#309).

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
`[vars]` and is committed, as are the rate limiting bindings. Edit it
directly, in both environments (see "Environments").

Only true secrets go through `wrangler secret put`, once per environment. For
production, `--env=""` names the top level, as every production command does
(see "Environments"):

```bash
pnpm --filter worker exec wrangler secret put GITHUB_WEBHOOK_SECRET --env=""
pnpm --filter worker exec wrangler secret put GITHUB_CLIENT_SECRET --env=""
pnpm --filter worker exec wrangler secret put APNS_AUTH_KEY_P8 --env=""   # paste the full .p8 PEM, BEGIN/END lines included
pnpm --filter worker exec wrangler secret put EMAIL_HASH_KEY --env=""     # paste the output of: openssl rand -base64 32
```

`EMAIL_HASH_KEY` must be at least 32 characters; without it, connect and refresh
answer `internal`. Set it once per environment and keep it: changing it makes
every stored email hash unmatchable until each account refreshes.

Builds from Xcode register as `sandbox` and TestFlight and App Store builds as
`production`, so one Worker serves both; there is no APNs host to switch.

## Environments

`wrangler.toml` has two. The top level is production, and production's commands
name it with `--env=""`; `--env staging` selects `[env.staging]`. With two
environments, wrangler warns when a deploy names neither, so every command here
names one.

|                 | Production                            | Staging                                       |
| --------------- | ------------------------------------- | --------------------------------------------- |
| Worker          | `shipped`                             | `shipped-staging`                             |
| Address         | `https://shipped.rmsy.workers.dev`    | `https://shipped-staging.rmsy.workers.dev`    |
| D1 database     | `shipped-devices`                     | `shipped-devices-staging`                     |
| GitHub App      | Shipped (`shipped-earn-your-scroll`)  | Shipped Staging, installed only on test repos |
| App builds      | Release: TestFlight and the App Store | Debug: builds from Xcode                      |
| Package scripts | `deploy:prod`, `db:migrate:prod`      | `deploy:staging`, `db:migrate:staging`        |

Staging has its own database, GitHub App, webhook secret, GitHub client secret
and `EMAIL_HASH_KEY`. It shares the Apple push key, since each device's pushes
already go to Apple's production or sandbox host by the environment it
registered with, and the Firebase project, so App Check's debug tokens work
against both. Rate limits are the same, in namespaces of their own. An
environment doesn't inherit vars, D1 databases, rate limits or the version
metadata, so `[env.staging]` declares each again, and `test/config.test.ts`
fails when either environment is missing one. The app picks its environment in
`ios/Shared/Backend/Environment.swift`; Debug builds stay on production until its
`debugBuildsUseStaging` is on.

**Every release goes to staging first.** Only Isaac creates, migrates, deploys
or sets secrets in either environment. Agents write the change and give him the
commands.

### Setting up staging

Once, in order:

1. Create the database, and paste the `database_id` it prints into
   `[[env.staging.d1_databases]]` in `wrangler.toml`:

   ```bash
   pnpm --filter worker exec wrangler d1 create shipped-devices-staging
   ```

2. Create the GitHub App "Shipped Staging" in Isaac's account settings, with the
   permissions and events in "The GitHub App", and:
   - Webhook URL `https://shipped-staging.rmsy.workers.dev/github/webhook`, with a
     new secret (`openssl rand -hex 32`), never production's.
   - The same Callback URL and Setup URL as the production App: the app's own
     `shipped://` addresses.
   - Installed only on test repos.

   Paste its client ID into `GITHUB_CLIENT_ID` under `[env.staging.vars]`, and
   its client ID and slug into `ios/Shared/Backend/Environment.swift`. Generate a
   client secret for step 3.

3. Set staging's secrets. The first asks to create the `shipped-staging` Worker:
   answer yes.

   ```bash
   pnpm --filter worker exec wrangler secret put GITHUB_WEBHOOK_SECRET --env staging
   pnpm --filter worker exec wrangler secret put GITHUB_CLIENT_SECRET --env staging
   pnpm --filter worker exec wrangler secret put APNS_AUTH_KEY_P8 --env staging   # the same .p8 as production
   pnpm --filter worker exec wrangler secret put EMAIL_HASH_KEY --env staging     # a new key: openssl rand -base64 32
   ```

4. Release to staging, below.
5. Once Debug builds use staging, run one on a phone: connect GitHub with the staging App, push a
   commit to a test repo, and see it count.

### Releasing to staging

```bash
pnpm --filter worker exec wrangler d1 migrations list shipped-devices-staging --remote --env staging
pnpm --filter worker db:migrate:staging     # only when the list shows a migration
pnpm --filter worker deploy:staging         # builds the landing page first
```

The deploy ends by printing `Current Version ID`. Check that version, with
`STAGING_WEBHOOK_SECRET` the webhook secret set in step 3 above:

```bash
node worker/scripts/smoke.ts https://shipped-staging.rmsy.workers.dev \
  --expect-version <version id> --webhook-secret "$STAGING_WEBHOOK_SECRET"
```

`migrations list` should now show none to apply. Then push a commit to a test
repo with a Debug build connected, see it count, and watch
`pnpm --filter worker exec wrangler tail --env staging` for errors. Go on to
production only if all of it passes. A deploy workflow (#378) takes over these
steps later.

### Releasing to production

Release to staging first, and check it. Then:

```bash
pnpm --filter worker db:migrate:prod     # only when production has a migration to apply
pnpm --filter worker deploy:prod
node worker/scripts/smoke.ts https://shipped.rmsy.workers.dev \
  --expect-version <version id>          # the one the deploy printed
```

The v1 release's full runbook is #133's.

### The smoke script

`scripts/smoke.ts` proves that the version just deployed is the one answering,
and that it loads. It changes no one's data. In order:

1. `GET /health` answers the expected version, asked up to 5 times, 3 seconds
   apart, because a new version takes a few seconds to answer everywhere. The
   newest migration it names is the newest in `migrations/`, or a later one: after
   a reverted release the schema stays ahead of the code.
2. `GET /log` without App Check answers 401 with the contract's
   `appCheckFailed`, so the router, App Check and the error body load.
3. With `--webhook-secret`: a signed `ping`, then a signed push
   (`contract/fixtures/github/push/squash-merged-to-main.json`), each answer 200.
   The push is from a made-up account that staging has no link to, so it is
   parsed and matched against accounts, and writes nothing to the log.

It prints each check that passes, and stops at the first that fails, naming it,
with exit code 1. Wrong arguments send nothing and exit 2.

**The webhook checks are for staging only.** The script refuses
`--webhook-secret` for every address but staging's and this machine's, so a
made-up push can never reach real users' logs, whatever address production
answers at.

Run it from the checkout that was deployed, since it compares with that
checkout's `migrations/`. Node runs it as it is (22.18 or later). Don't run it
through `pnpm exec`: when a check fails, pnpm prints the whole command, the
secret included. To try it on
`pnpm dev`, take the version from `curl http://localhost:8787/health`.

### Tail logs

```bash
pnpm --filter worker exec wrangler tail --env=""        # production
pnpm --filter worker exec wrangler tail --env staging   # staging
```

## Scripts

| Script                    | What it does                                                 |
| ------------------------- | ------------------------------------------------------------ |
| `pnpm dev`                | `wrangler dev` (local Miniflare loop)                        |
| `pnpm deploy:prod`        | `wrangler deploy --env=""` to production (Isaac only)        |
| `pnpm deploy:staging`     | `wrangler deploy --env staging` to staging (Isaac only)      |
| `pnpm db:migrate:local`   | Applies the migrations to the local database                 |
| `pnpm db:migrate:prod`    | Applies the migrations to production's database (Isaac only) |
| `pnpm db:migrate:staging` | Applies the migrations to staging's database (Isaac only)    |
| `pnpm test`               | Vitest (Workers pool) with coverage                          |
| `pnpm lint`               | `eslint .` (root config)                                     |
| `pnpm typecheck`          | `tsc --noEmit`                                               |
| `node scripts/smoke.ts`   | Checks a deployed Worker (see "The smoke script")            |

`vitest.config.ts` gives the tests the Worker's bindings, the rate
limiters included, as in `wrangler.toml` (connect's allows more, since every
test calls from one address), and both of its environments as
wrangler reads them, for `test/config.test.ts`. A route test that checks a limit
swaps in fakes with `envWithFakeLimiters` from `test/helpers.ts`, which also
holds `seedAccount` and `expectError`.

> Note: `pnpm test` boots a local Miniflare/workerd process which binds to
> `127.0.0.1`. Run from a shell that can open loopback ports (most sandboxed
> CI runners are fine; locked-down sandboxes are not).

## Silent push payload

The contract's push payload (`contract/README.md`, "Push payload"), built by
`src/payload.ts`. See "Counting" for what goes in it.
