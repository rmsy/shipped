# The contract

What the phone, its extensions and the Worker store and say to each other. The
app and the Worker are released separately, so these formats are what lets
either side change without breaking the other.

- **Wire formats**: Zod schemas in [`worker/src/contract.ts`](../worker/src/contract.ts)
  and Swift types in [`ios/Shared/Models/Wire/`](../ios/Shared/Models/Wire/).
- **The device's models**: Swift types in [`ios/Shared/Models/`](../ios/Shared/Models/),
  stored in the app group and synced through iCloud. The Worker never sees them.
- **Fixtures**: [`fixtures/`](fixtures/), one folder per wire format. The Worker's
  tests (`worker/test/contract.test.ts`) and the iOS unit tests
  (`ios/SharedKitTests/Contract/`) both decode every file and check that it
  encodes back to the same JSON. `fixtures/github/` holds GitHub's own deliveries
  (#84) and is not one of our formats.
- **Releases**: [`releases.json`](releases.json), every app version released on the App Store with the day it was, oldest first: `{ "version": "1.0", "released": "2027-01-15" }`.
  The Worker reads it to work out which versions it still supports.
  Add a version's line when it is released, never for a TestFlight build.

Both sides are frozen: see "Changing a format" below.

## Conventions

- Keys are camelCase.
- On the wire, times are whole Unix seconds (UTC). The device's own models keep
  the fraction. Encode and decode with `ContractCoding` in Swift, never a bare
  `JSONEncoder`.
- An optional field with no value is left out. The wire never carries `null`.
- A reader ignores keys it doesn't know, so a newer sender is understood.
- **Commit IDs** have one form everywhere, in the push, the log and the day
  records: the first 12 hex characters of the SHA, lower case
  (`toCommitId` in TypeScript, `CommitID(sha:)` in Swift). Twelve characters
  keep the push small, and a collision between two of one person's commits is
  vanishingly unlikely.
- **Accounts** are GitHub's numeric user IDs. Usernames can change; the ID
  never does.
- **Repos** are `owner/name` as GitHub spells them. Compare them
  case-insensitively.
- **Link keys** are 256 random bits, base64url without padding (43
  characters). They travel in the `Shipped-Link-Keys` header, separated by
  commas, never in a URL.

## Commits

One counted commit, as both the push and the log carry it:

| Field           | Meaning                                                                                       |
| --------------- | --------------------------------------------------------------------------------------------- |
| `id`            | The commit ID                                                                                 |
| `repo`          | `owner/name`                                                                                  |
| `branch`        | The branch it arrived on                                                                      |
| `defaultBranch` | The repo's default branch when it arrived                                                     |
| `receivedAt`    | When GitHub received the push that first brought it                                           |
| `landedAt`      | When GitHub received the push that brought it to the default branch. Left out until then      |
| `weight`        | 1, or a squash merge's pull request commit count                                              |
| `squash`        | Whether it is a squash merge                                                                  |
| `accounts`      | The linked accounts it counts for: author, co-authors, or the pull request's author           |
| `coAuthors`     | Of `accounts`, those named only in a Co-authored-by line. Always sent, empty when none        |
| `message`       | The first line of the commit message, at most 100 UTF-8 bytes. Left out when blank. Push only |

A commit counts on the day GitHub received the push, never the time written in
the commit. **One commit, two arrivals**: a commit pushed to a branch and merged
later reaches the default branch in a second push (GitHub marks it
`distinct: false`). The Worker sends it again with `landedAt`, so "Default branch
only" counts it on the day it landed and "Any branch" on the day it was first
pushed. A commit pushed straight to the default branch has both times, equal.

**A weight can rise**: a squash merge is recognised when its pull request event
arrives, which can be after the push, so the same commit can arrive again with a
higher weight. Every merge of two versions of a commit (push, log, iCloud) keeps
the earliest of each time and the higher weight, and never lowers one. It keeps
every account either version names, and as co-authors every account a version
names as one. A version without `coAuthors` (from before the field existed)
doesn't say who co-authored it, so it adds none; when no version says, every
account counts as an author.

## Push payload

The silent push carries `{"aps": {...}, "shipped": <payload>}`. The payload:

| Field       | Meaning                                                                                  |
| ----------- | ---------------------------------------------------------------------------------------- |
| `v`         | 1. A device that doesn't know the version decodes nothing and catches up                 |
| `commits`   | Commits for this device's accounts, at most 20                                           |
| `more`      | Something was left out to fit: catch up from the log                                     |
| `uncounted` | "Commits didn't count": the pushing account, a count, and at most three emails           |
| `accounts`  | Accounts whose state changed: `active`, `needsReconnect`, `appNotInstalled` or `removed` |

An account's state is `active`, `needsReconnect` (GitHub no longer lets
Shipped read it, so the user reconnects it), `appNotInstalled` (it reaches no
installation of the GitHub App, so the user connects GitHub again and nothing
locks meanwhile) or, from the Worker only, `removed`.

Apple allows 4,096 bytes for the whole notification. The `shipped` value may
take at most 3,584 of them as compact JSON, and `aps` at most 480, so even a
visible alert fits. An alert's text is cut by UTF-8 bytes, not characters. The
Worker adds commits until the next would go over and sets
`more` if any were left out. A commit left out of a push loses its message line,
since the log never carries one. The emails are passed through and never stored.

## Calls

Every call from the app carries App Check. Calls for an account carry its link
key in the `Shipped-Link-Keys` header.

Two more headers let the app and the Worker know each other's versions (#375).
Both are optional, and neither side refuses a call for a missing or malformed one:

- **`Shipped-App-Version: <version> (<build>)`**, for example `1.0 (42)`, may be on every call from the app.
  The version and the build are each one to three whole numbers separated by dots, without leading zeros.
  Missing or malformed means "before 1.0".

- **`Shipped-Minimum-Version: <version>`**, for example `1.0`, is on answers to the app, errors included, once there is a minimum: the oldest app version the Worker supports.
  It is never lowered.
  An app keeps the last one it saw, since an answer goes out without it when the Worker can't read it in time, and an app that doesn't know the header ignores it.
  The Worker answers older versions all the same: telling the user to update is the app's part.
  Versions compare number by number, so `1.10` is above `1.9`, and `1.0` is `1.0.0`.

| Call                         | Body                                                                                           | Answer                                                                                                                             |
| ---------------------------- | ---------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `POST /accounts/connect`     | `githubToken` from Shipped's own sign-in, and optionally the link keys the device holds        | `account`, and a new `linkKey` unless one of the keys sent is already the account's. No key is ever revoked                        |
| `POST /accounts/:id/refresh` | `githubToken`, with the link key                                                               | `account`, with its current username                                                                                               |
| `DELETE /accounts/:id`       | None, with the link key                                                                        | 204. Every key, link and log row of the account is gone                                                                            |
| `POST /device/register`      | `deviceId`, `pushToken` (hex), `environment` (`production` or `sandbox`), `linkKeys` (1 to 10) | `results`: one per key, in order: `linked` with its account, or `refused` with `badLinkKey`, `needsReconnect` or `appNotInstalled` |
| `DELETE /device/:pushToken`  | None                                                                                           | 204                                                                                                                                |
| `PUT /device/state`          | `deviceId`, `pushMode`, and optionally `goalMetUntil` and `commitsLeft`, with the link keys    | 204. Stored exactly as sent: a field left out clears it                                                                            |
| `GET /log?since=<asOf>`      | None, with the link keys                                                                       | `v`, `asOf`, the `commits` written or changed since `since` (no messages), and the `accounts` whose keys were valid                |

Connect's keys are optional, and only ever compared with the keys of the account
the GitHub token belongs to. When one of them is that account's, the answer has
no `linkKey` and the device keeps the key it has, so connecting an account that
already works on the device leaves no unused key behind (#317). Without the
header, or with no key of that account in it, the answer has a new key: a
device that has none, or whose key stopped working, gets one, and the account's
other keys keep working.

`deviceId` is a random UUID the device makes once and never syncs, so a new push
token replaces the device's old one. `pushMode` is the notification choice
(`everyCommit`, `bigMoments` or `never`), or `never` when this device's switch or
iOS turned notifications off. Without `since`, the log answers all 7 days; the
next call passes the `asOf` of the last answer.

## Errors

Every error has the body `{"code", "message"?, "retryAfter"?}`. `message` is for
logs and is never shown. `retryAfter` is in seconds.

| Code                 | Status | When                                                        |
| -------------------- | ------ | ----------------------------------------------------------- |
| `invalidRequest`     | 400    | The body or query failed validation                         |
| `appCheckFailed`     | 401    | App Check was missing or invalid                            |
| `badLinkKey`         | 401    | A link key is unknown, or its account was removed           |
| `githubTokenInvalid` | 401    | GitHub refused the token sent to connect or refresh         |
| `notFound`           | 404    | No such account or device                                   |
| `needsReconnect`     | 409    | GitHub no longer lets Shipped read the account              |
| `appNotInstalled`    | 422    | The token reaches no installation of the Shipped GitHub App |
| `rateLimited`        | 429    | Too many requests; see `retryAfter`                         |
| `internal`           | 500    | Anything else                                               |
| `githubUnreachable`  | 502    | GitHub didn't answer, or answered with an error             |

## The device's models

All in `ios/Shared/Models/`. Nothing here reaches the server.

| Type                       | Where it lives | What it holds                                                                                                                                                                                                                                                                                        |
| -------------------------- | -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `DayRecord`                | iCloud         | A day's counted commits (`CommitRecord`, with message lines), when the goal was met, when the recap was seen, and how the day ended (`DayClose`: the goal in effect, the count, whether it was a counting day, a day off or a lapsed day, and the day end it was counted by, `countedBy`, from #159) |
| `UserSettings`             | iCloud         | Goal, day end, which days count, the branch rule and each repo's own, what counts by owner and by repo, co-authored commits, the notification choice, linked accounts, and the "commits didn't count" dismissals. Each setting carries when it changed                                               |
| `LinkedAccount`            | iCloud         | An account's ID, username and state. A removed one keeps its entry with `removedAt`, so it stays removed when devices merge                                                                                                                                                                          |
| `PassUse`                  | iCloud         | One emergency pass use, named by its week's Monday                                                                                                                                                                                                                                                   |
| `SyncedMarkers`            | iCloud         | "Streak ended" seen, the start-fresh day, the last review prompt, dismissed messages                                                                                                                                                                                                                 |
| `RepoCatalog`              | iCloud         | The owners and repos the filter screens list, and when GitHub last reported them                                                                                                                                                                                                                     |
| `DeviceSetup`              | This device    | Device ID, Screen Time allowed, picked apps, push token and environment, "notify on this device"                                                                                                                                                                                                     |
| `DeviceMarkers`            | This device    | Catch-up and registration bookkeeping, the last device state sent, the latest "commits didn't count" notice, the last lock decision                                                                                                                                                                  |
| `SubscriptionState`        | This device    | The subscription as RevenueCat last reported it, for the extensions                                                                                                                                                                                                                                  |
| `LockInput`, `LockOutcome` | Not stored     | What the lock decision reads, and its answer with the reason                                                                                                                                                                                                                                         |

What counts, by owner and by repo: an org or account with no switch counts. A
repo's own setting wins over its owner's switch, and a repo with none follows its
owner, including repos added later and repos not in the list. Setting keys are
lower case.

**Unknown fields survive.** Every stored model except the small closed ones
(`Stamped`, `RepoCatalog`'s entries, `LockOutcome`) keeps the keys it doesn't
know and writes them back, so a field added by a newer version of the app is not
dropped by an older one on the same iCloud account.

## Changing a format

Once #86 merged, `contract/` and `ios/Shared/Models/` are frozen: a ticket that
finds the contract missing something stops and raises it rather than changing it
in its own pull request. When a change is agreed, it must work with the previous
version of the other side, because the app and the Worker ship separately and
people update the app late:

- Add fields as optional, and give a stored model's new field a default when it
  is missing.
- Add no new values to an enum the other side already reads: an older reader
  refuses the whole message.
- Never reuse a field, or change what one means or its type. Retire it and add
  a new one.
- A change the other side can't read needs a new push payload `v`, and a plan
  for the devices still running an app that only reads the old one.
- Add a fixture for the new shape. Both test suites must decode it.
