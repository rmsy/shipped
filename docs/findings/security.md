# Security review of linked accounts, link keys and the Worker

Findings for [#132](https://github.com/rmsy/shipped/issues/132), December 18, 2026,
on `main` at `083710d`. The architecture's "Security check of linked accounts" was
a design-level check; this one reads the code as built, answers each row of its
threat table with file and line, and tests its four conditions.

What was done:

- The Worker (`worker/src/`, its migrations and `wrangler.toml`) and the iOS account
  code (`ios/Shared/Accounts/`, `ios/Shared/Backend/`, `PKCE.swift`,
  `TokenManager.swift`, `KeychainStore.swift`, `GitHubConnect.swift`,
  `PushRegistration.swift`, `AppDelegate.swift`) were read in full.
- Tests were added in [`worker/test/security/`](../../worker/test/security/) and
  [`ios/SharedKitTests/Security/`](../../ios/SharedKitTests/Security/). Each
  condition's test was run with that condition taken out of the code, and failed
  (see "The four conditions").
- `/security-review` was run over the same code. Its output is at the end.

Nothing here was run on a phone or against the deployed Worker, and this is not a
penetration test. Line numbers are as of `083710d`.

## Summary

No high findings. Two medium findings, which block #134, and three low ones each have
an issue. The notes after them need no code change but are things Isaac should know
or rule on. All four conditions hold.

| ID  | Severity | Finding                                                                                    | Issue                                              |
| --- | -------- | ------------------------------------------------------------------------------------------ | -------------------------------------------------- |
| S1  | Medium   | Connect and refresh accept a GitHub user token that another GitHub App issued              | [#388](https://github.com/rmsy/shipped/issues/388) |
| S2  | Medium   | Removing an account on a device that holds no key for it never reaches the Worker          | [#389](https://github.com/rmsy/shipped/issues/389) |
| S3  | Low      | Sentry records request URLs: the push token now, repo names once history calls GitHub REST | [#390](https://github.com/rmsy/shipped/issues/390) |
| S4  | Low      | A device's registration can be moved or removed by anyone holding its push token or ID     | [#391](https://github.com/rmsy/shipped/issues/391) |
| S5  | Low      | A push can carry the repo and branch of another account's row for the same commit ID       | [#392](https://github.com/rmsy/shipped/issues/392) |
| N1  | Note     | Access is checked per installation, not per repo                                           | none: for Isaac                                    |
| N2  | Note     | Deleted rows stay in D1 Time Travel for its retention window                               | none: for Isaac                                    |
| N3  | Note     | App Check is the only gate on most routes, and debug builds' tokens work on production     | none: #137 (staging) narrows it                    |
| N4  | Note     | A signed webhook delivery can be replayed                                                  | none                                               |
| N5  | Note     | `wrangler tail` may show the link-key header                                               | none: Isaac to check                               |

## Findings

### S1. Connect and refresh accept a token from any GitHub App (medium, #388)

`POST /accounts/connect` (`worker/src/accounts.ts:58`) and `POST /accounts/:id/refresh`
(`:97`) take a GitHub user token and ask GitHub who it belongs to (`askGitHub`,
`:266`). Nothing checks that Shipped's App issued it. `GET /user/installations`
(`worker/src/github-api.ts:51`) lists the installations of whichever App issued the
token, and those IDs are stored as the account's (`replaceGitHubRows`,
`accounts.ts:207`). A personal access token or an OAuth App token is refused, because
GitHub answers 403 to them there. A `ghu_` token from another GitHub App is accepted.

So whoever holds a victim's token from another App (its operator, or anyone who
reaches its token store), plus an App Check token from a genuine copy of Shipped, can
get a link key for the victim's account. Its commits don't reach them at first,
because the stored installation IDs are the other App's. But once the victim
reconnects or refreshes, the real installations are back and the attacker's key still
works: it reads the 7-day log and can register a device for the victim's pushes,
until the victim removes the account. If the other App reaches nothing, the token
alone triggers `refuseUninstalled` (`accounts.ts:306`), which drops the victim's
installations and marks the account for reconnecting.

This is the threat table's first row, "linking an account you don't control". The
fix is GitHub's `POST /applications/{client_id}/token`, which the Worker can call
with the client secret it already holds.

### S2. A removal without a key never reaches the Worker (medium, #389)

`AccountRemoval.run` (`ios/Shared/Accounts/AccountRemoval.swift:56`) deletes the
account on the Worker only when this device holds its key. Without one, the removal
is local: the synced settings mark the account removed and the Worker keeps every
key. The doc comment there expects a device with the key to finish it, but nothing
does. A device that holds the key and sees the removal only stops presenting it
(`Ingest.presented`, `ios/Shared/Ingest/Ingest.swift:50`) and leaves it in iCloud
Keychain. So every other copy of the key, a stolen one included, keeps working.

The device without a key is the iCloud Keychain-off device before it reauthorizes,
or one whose key hasn't arrived. This is the threat table's "an account is removed
on one device" row, and condition 2's promise that a user can cut off old devices.

### S3. Sentry records request URLs (low, #390)

`startSentry()` (`ios/Shipped/AppDelegate.swift:34`) keeps sentry-cocoa's defaults,
which record each request's URL as a network breadcrumb, as a span when a trace is
sampled, and in an event for a 5xx answer. Headers and bodies aren't recorded, so
link keys and GitHub tokens never reach Sentry. URLs do: `DELETE /device/<pushToken>`
puts the push token there, `/accounts/<id>` names the account, and once history
(#103) calls GitHub REST paths that name repos, private repo names would follow. This
is read from sentry-cocoa 8.58.4's documented defaults, not seen in Sentry.

### S4. A device's registration can be moved by its push token or ID (low, #391)

`POST /device/register` (`worker/src/devices.ts:58`) with any valid link key, even the
caller's own, and a victim's device ID replaces that device's push token and links.
With a victim's push token instead, it deletes the victim's row and takes the token
(`:177`). `DELETE /device/:pushToken` (`:92`) needs only App Check and the token. The
victim's phone hears nothing until its next registration (at most a day). It never
counts the attacker's commits, because a phone counts only its own linked accounts
(`Filters.isLinked`, `ios/Shared/Counting/Filters.swift:34`). The device ID and the
push token are never given out, apart from S3, so this is low. Whether to close it is
Isaac's call (`needs-isaac`).

### S5. A push can name another account's repo for the same commit (low, #392)

`writeCounted` (`worker/src/log.ts:296`) answers every row of the push's commit IDs,
from every account (`SELECT_ROWS`, `:261`). The merged entry keeps the repo and
branches of the earliest arrival. `commitsForDevice` (`worker/src/payload.ts:28`) cuts
the entry's accounts to the device's, but not its repo. So when one commit counts for
two linked accounts in different repos, for example a commit two people co-authored
that one pushed to a private repo first and the other later pushed to their fork, the
second person's push names the first person's private repo. A commit ID is only the
SHA's first 12 hex characters, so two different commits sharing them merge the same
way: by chance, or because someone who learned a victim's commit ID made a commit
whose SHA starts with it (about 2^48 tries) and pushed it to their own repo. `GET /log`
reads only the presenting accounts' rows and doesn't do this.

### N1. Access is per installation, not per repo

An account counts in every repo of an installation it can reach
(`directoryFor`, `worker/src/github.ts:298`, joining on `installation_id`). The Worker
hears an uninstall, a suspension, a revoked sign-in, leaving an org and a
collaborator removed from a repo (`LOSSES`, `worker/src/access.ts:49`), which is
condition 3. It doesn't hear a user losing one repo inside an org they stay in (a team
change, say), and a refresh doesn't change that, since they still reach the
installation. A later commit in that repo that names them as co-author still sends
them its repo name and message line. Only a commit that names them reaches them, so
this is accepted here; tracking per-repo access would need the repo lists, which the
Worker deliberately doesn't keep.

Losing access also leaves the rows already in the log: after an uninstall or leaving
an org, the account's key still reads that installation's commits from before, with
their repo and branch names, until they age out after 7 days (the condition 3 tests
show this). They are the user's own commits, which they already saw, so this is
accepted too; hiding them would mean keeping each row's installation.

### N2. "Deleted" includes D1 Time Travel

Removing an account deletes its rows in one batch (`removeAccount`,
`worker/src/accounts.ts:193`), and the daily cron (`worker/wrangler.toml:43`, `pruneLog`,
`worker/src/log.ts:453`) deletes log rows outside the window. Both are real `DELETE`s,
tested below. But D1 keeps Time Travel history, from which the database can be
restored to an earlier minute for its retention window (30 days on the paid plan, per
Cloudflare's docs). So for that window, whoever controls the Cloudflare account can
still recover deleted rows. The privacy policy should say so, or say "within 30
days".

### N3. App Check is the only gate on most routes

App Check is on every route but the webhook: `/accounts` (`accounts.ts:51`), `/device`
(`devices.ts:51`), `/log` (`log.ts:62`) and `/oauth` (`index.ts:37`). It proves a
genuine app, not a user, so a person with a genuine app can call any route. The link
key is what authorizes, so that's by design. Two things widen it a little:

- `verifyAppCheckJwt` (`worker/src/app-check.ts:52`) checks issuer, audience,
  expiry, `typ` and that `sub` is present, but not that `sub` is Shipped's iOS app ID.
  Any app in the same Firebase project passes. Pin it if the project ever holds
  another app.
- Debug builds use `AppCheckDebugProvider` (`ios/Shipped/AppDelegate.swift:15`), and
  there is only a production Worker, so every debug token registered in Firebase
  works against production. Keep that list short, and revoke tokens no longer in use.
  Staging (#137) fixes this.

Rate limits: registration allows 10 a minute per device ID and the log 30 a minute
per set of keys (`devices.ts:63`, `log.ts:79`). The device ID is the caller's choice,
so registration's limit doesn't slow key guessing. Guessing is hopeless anyway: a key
is 256 random bits (`newLinkKey`, `worker/src/link-keys.ts:21`). Connect, refresh,
remove and device state have no limit, but each needs a GitHub token or a key; the
OAuth routes need a code and its verifier, or a refresh token. `DELETE /device/:pushToken`
has no limit either and needs only App Check and the push token (S4).

### N4. A signed delivery can be replayed

The webhook doesn't remember delivery IDs. Someone who captured a signed delivery
could send it again; a commit already in the log isn't changed (the log keeps the
earliest time), but one pruned after 7 days would be counted again, on the replay's
day. Capturing a delivery needs GitHub's or Cloudflare's side of TLS, so this is only
noted.

### N5. `wrangler tail` may show the link-key header

The Worker never logs a link key. Cloudflare's tail and trace events include
request headers, and `Shipped-Link-Keys` is a custom header, which Cloudflare may not
redact. If so, whoever can tail the Worker sees link keys. Isaac can check with one
`wrangler tail` while the app catches up; if keys show, they should move to a header
Cloudflare redacts (such as `Authorization`).

## The threat table, row by row

| Threat                                       | What the code does                                                                                                                                                                                                                                                                                                                                                 | Verdict                                       |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------- |
| Linking an account you don't control         | A key is issued only after GitHub answers `/user` for the token (`accounts.ts:58`, `askGitHub` `:266`). The app runs its own PKCE sign-in first (`GitHubConnect.swift:235`).                                                                                                                                                                                       | **Gap: S1.** Any GitHub App's token is taken. |
| Registering for someone else's commits       | Registration and the log need the account's key: 256 random bits (`link-keys.ts:21`), stored as its SHA-256 (`:28`), compared in constant time (`:40`, `bytes.ts:37`). A made-up key links nothing and creates no device (`devices.ts:173`). An unknown account answers like a wrong key (`link-keys.ts:60`).                                                      | Covered. Tested.                              |
| A key holder adding repos or installations   | Installations come only from GitHub's answer for a token (`replaceGitHubRows`, `accounts.ts:207`). Refresh checks the key before asking GitHub, then that the token is the same account's (`:109`). No route reads installations from a request.                                                                                                                   | Covered. Tested.                              |
| The Worker's database leaks                  | It holds key hashes (`0002_v1.sql`, `link_keys`), keyed email hashes (`email-hash.ts:47`), account IDs and logins, installation IDs, push tokens, and 7 days of repo and branch names. No GitHub token, key, address or message: the existing test "stores neither the token, the key nor any email address" in `worker/test/accounts.test.ts` checks every table. | Accepted, as designed.                        |
| Someone takes over the user's iCloud account | They get the link keys from iCloud Keychain, so 7 days of commit metadata and future pushes with message lines. No GitHub token (this-device-only, `KeychainItems.swift:31`), no code. Removing the account cuts them off (condition 2, but see S2).                                                                                                               | Accepted, as designed.                        |
| The user leaves an org but the link stays    | Uninstall, suspension, leaving the org and repo collaborator removal drop the installation (`access.ts:49`, `dropInstallation` `:132`); a revoked sign-in marks the account (`markRevoked` `:111`). Counting looks only at accounts with the push's installation (`github.ts:317`).                                                                                | Covered by condition 3. Tested. Residual: N1. |
| An account is removed on one device          | With a key, the Worker deletes every key, link, installation, email hash and log row in one batch (`accounts.ts:139`, `removeAccount` `:193`), and the device deletes its key, which iCloud Keychain deletes everywhere (`AccountRemoval.swift`).                                                                                                                  | **Gap: S2** when that device has no key.      |
| iCloud Keychain is turned off                | The device sees a linked account without a key and, after five minutes, offers Reauthorize (`DeviceRegistration.needingReauthorization`, `DeviceRegistration.swift:237`), which connects it with its own key (`GitHubConnect.reauthorize`, `GitHubConnect.swift:189`). Connecting adds a key and keeps the others (`accounts.ts:87`).                              | Covered by condition 4. Tested.               |

## The four conditions

Each has a test in `worker/test/security/conditions.test.ts`, driven through the
Worker's routes and webhook. To show each test depends on its condition, the condition
was taken out of the code and the tests run again (the changes were not kept):

| Condition                                 | Taken out by                                           | Result                                |
| ----------------------------------------- | ------------------------------------------------------ | ------------------------------------- |
| 1. Email hashes are keyed                 | `emailHash` making a plain SHA-256                     | both condition 1 tests failed         |
| 2. Removing an account deletes every key  | `DELETE /accounts/:id` deleting only the presented key | the condition 2 test failed           |
| 3. Drop links when access ends            | `handleAccess` changing nothing                        | all three condition 3 tests failed    |
| 4. A fallback when iCloud Keychain is off | connect deleting the account's other keys              | the condition 4 test failed (and 2's) |

- **Condition 1**: no address is stored, no unkeyed SHA-256 of the address matches the
  stored hash, and a push naming the account only by address counts under the
  Worker's secret and not under another.
- **Condition 2**: with two devices on two keys, removing with one kills both keys for
  the log and for registration, and no device hears the next commit; connecting again
  issues a new key and the old ones stay dead.
- **Condition 3**: after an uninstall, the org's next commit reaches no device; after
  `member_removed`, a co-authored commit in the org reaches no device while the
  personal installation still counts; a key with a refused or another account's
  token can't put the installation back.
- **Condition 4**: a second device that connects itself gets its own key, both devices
  hear the account's commits and read its log, and the first device's key still
  registers.

The iOS side of condition 4 (offering Reauthorize when the key never arrives) is in
`DeviceRegistrationTests`, and of condition 2 (deleting the key and token here) in
`AccountRemovalTests`; this review added no copies of them.

## The other checks

- **Webhook signature**: HMAC-SHA256 of the raw body with the webhook secret, the
  `sha256=` prefix required, the hex parsed strictly and compared in constant time,
  before anything is parsed (`verifyWebhookSignature`, `github.ts:64`; `:188`). Sound.
  See N4 for replays.
- **App Check on every route**: yes, but the webhook, which is signed instead. See N3.
- **Rate limits**: see N3.
- **Logs, errors, analytics and Sentry**: no Worker log line carries a key, token,
  address, repo name or message (every `console.*` in `worker/src/` prints a fixed
  label, counts, a delivery ID, a check's reason or an error object; the webhook
  body is never logged). Error bodies carry fixed messages (`errors.ts`). The app's
  analytics events take only our own enum values (`Analytics.swift:8`). The token
  debug log prints only OAuth error fields, and only in debug builds
  (`TokenManager.swift:242`). Sentry: see S3.
- **The GitHub token is this-device-only, and the link key is in the shared keychain
  group and nowhere else**: tokens are written `AfterFirstUnlockThisDeviceOnly`, not
  synchronizable (`KeychainItems.swift:31`, `GitHubTokenStore.swift:24`); keys
  synchronizable (`LinkKeyStore.swift:23`), both in the team's access group
  (`KeychainStore.swift:16`); `KeychainTests` checks both. The new `SecretsTests`
  checks that a registration leaves no key in the shared store or in the
  registration state (which keeps only a SHA-256 of token, environment and keys,
  `DeviceRegistration.swift:195`), and that no Worker call puts a key or a token in
  its URL. 0.1's keychain token, which wasn't this-device-only, is deleted at launch
  (`PushRegistration.swift:73`).
- **The 7-day pruning really deletes**: the daily cron runs a `DELETE` of rows that
  neither arrived nor changed in the window (`log.ts:453`); `worker/test/e2e.test.ts`
  tests it. See N2 for Time Travel.
- **OAuth state and PKCE**: each sign-in makes a 64-character verifier from
  `SecRandomCopyBytes` (`PKCE.swift:14`) and a 16-byte random state, and refuses a
  callback whose state differs or is missing (`GitHubConnect.swift:281`). The install
  callback's state is checked only when GitHub returns one (`:274`), which is
  harmless: nothing is taken from it. `ASWebAuthenticationSession` (`:336`) gets the
  callback itself, so another app claiming `shipped://` can't. The Worker's token
  exchange adds the client secret (`oauth.ts:70`), behind App Check.
- **More than one key per account (#89)**: what one stolen key allows is in the next
  section.

## What one stolen link key allows

With one of an account's keys, someone can:

- register any number of their own devices for the account's pushes, which carry
  repo, branch and the first line of each commit's message;
- read the account's 7-day log (repo and branch names, times);
- set push mode and goal state on a device they registered;
- remove the account everywhere, which is disruptive but cuts them off too.

They can't add installations or repos, mint more keys (connect needs GitHub), or
touch another account. Because connecting adds a key and never revokes others, the
victim reconnecting doesn't cut them off, and keys never expire or show anywhere. The
one way out is removing the account (condition 2), which S2 must make reliable.
That's the trade the December 15 ruling made so that a reconnect never cuts off the
user's other devices; this review doesn't recommend changing it. A list of keys with
"last used" and a per-key revoke would be the next step if that ever matters.

## The requirements doc's open question

"Multiple accounts security: confirm linking several GitHub accounts and syncing them
through iCloud is safe." Answered part by part:

- **Where each account's tokens live and whether they sync**: each device's GitHub
  tokens stay in that device's keychain, this-device-only, and never sync or restore
  to another device. Link keys sync through iCloud Keychain, end-to-end encrypted.
  The Worker keeps neither. Holds.
- **A device can only add an account its user proved they own**: a sign-in to GitHub
  is needed, but the Worker accepts a token from any GitHub App, not only Shipped's.
  **Holds once #388 is fixed.**
- **Removing an account on one device revokes it everywhere**: yes when that device
  holds a key; not when it doesn't. **Holds once #389 is fixed.**
- **The server still only stores what it needs**: yes. Hashes of keys and of verified
  addresses, account IDs and logins, installation IDs, devices and 7 days of commit
  metadata, all deleted on removal. No token, key, address or message. Keep N2 in mind.

So the question can close when #388 and #389 merge.

## For Isaac

1. Rule on S4 (#391): close the push-token and device-ID paths, or accept them.
2. Check N5 with one `wrangler tail` while a phone catches up.
3. Keep the App Check debug tokens in Firebase to the ones in use (N3).
4. Decide whether the privacy policy mentions D1's restore window (N2).
5. Close the requirements doc's open question once #388 and #389 merge.

## `/security-review` output

`/security-review` reviews a branch's diff, so it was run on a scratch branch that adds
the reviewed files to an empty tree. Its first pass reported one finding at 7/10; its
false-positive filter scored it 6/10, below the skill's bar of 8, so the skill's own
report lists nothing. The finding is S1 above, which this review rates medium. Its
first pass, as written:

> **1. `/accounts/connect` accepts a GitHub user token from any GitHub App, so whoever
> holds one can get a link key for that user's account.** `worker/src/accounts.ts:58-95`,
> root cause `worker/src/github-api.ts:51-61`. Medium, confidence 7/10. Connect treats
> a GitHub token that `/user` resolves to user X as proof of being X and gives out a new
> link key for X. `fetchAccessibleInstallationIds` keeps every installation ID from
> `GET /user/installations` and never checks the App; the Worker never calls
> `POST /applications/{client_id}/token`. Recommendation: check the token against
> Shipped's App before trusting it, in connect and refresh, and don't run
> `refuseUninstalled` for a token that fails.
>
> **Checked and dismissed**: the webhook HMAC (sound); App Check (`sub` not pinned to
> the app ID, theoretical); link keys (no cross-account path); `PUT /device/state`
> (needs a key of the device's account); `POST /device/register` and
> `DELETE /device/:pushToken` (need the victim's device ID or push token, never given
> out); `/log` and push payloads across accounts (cut to the device's accounts);
> commit attribution (forged lines can only credit a victim); SQL (every value bound,
> interpolated parts constant); the OAuth proxy (needs App Check plus a code and its
> verifier); logging (no secrets); iOS (PKCE S256 and state checked, keys in a header,
> HTTPS only, the Sentry DSN public by design).

The filter's verdict: real, medium at the low end; personal access tokens and OAuth
App tokens are refused, so it takes a `ghu_` token from another GitHub App, which
narrows who can use it.
