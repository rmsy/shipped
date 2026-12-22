# Accounts

Linked GitHub accounts on this device (#102): connecting one, where its link key
and GitHub token live, registering this device for its commits, refreshing it, and
removing it. GitHub is only a source of commits here, never the user's identity:
there is no Shipped account.

## Where things live

| What                                  | Where                                                         | Reaches                                                                                    |
| ------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| Link key, one per account             | Keychain, synchronisable, shared access group (`LinkKeyStore`) | The user's other devices through iCloud Keychain, and the extensions. Never the Worker     |
| GitHub tokens, one set per account    | Keychain, this device only (`GitHubTokenStore`)               | Nowhere else: not synced, not restored to another device                                   |
| The account (ID, username, state, who connected it) | `UserSettings.accounts`, synced                 | The other devices through iCloud (#105)                                                    |
| What this device last registered      | The app's own defaults (`RegistrationState`)                  | Nowhere else                                                                               |

Link keys are readable after the first unlock, so the shield's button and background
refresh can catch up while the phone is locked. Keychain items are named by the
account's numeric ID; a token item by `<id>/<name>`, with `TokenManager`'s names.

Every keychain call goes through `KeychainItems`, which builds the queries and turns
any answer but success or "not found" into `KeychainError` (#318). `KeychainStore`
is what's left of 0.1's single token: `PushRegistration` deletes all its items at
launch.

## Connecting

`GitHubConnect` (in `Shipped/Services/`) runs the whole step in the system's web
sheet:

1. Installs the GitHub App, or picks its repos if it is installed
   (`github.com/apps/<slug>/installations/new`, with a state that must come back
   unchanged if it comes back at all).
2. Runs Shipped's own sign-in with PKCE and a random state, and exchanges the code
   for tokens through the Worker's `/oauth/exchange`. Adding a second account asks
   GitHub for its account picker.
3. Asks GitHub which account signed in, then `POST /accounts/connect` with the
   token and this device's link key for that account, if it holds one: the Worker
   checks the token with GitHub and answers with the account, and a new link key
   unless the key sent is already that account's (#317). If GitHub can't say, no
   key is sent and the Worker makes a new one.
4. Keeps a new key in iCloud Keychain (or the key it has, when the answer has
   none), the token on this device, and the account in the synced settings
   (`LinkedAccounts.connected`), then registers again.

Its outcomes: `connected`, `alreadyLinked` (linked and working here, and the
Worker made no key: only this device's token is kept), `cancelled`,
`appNotInstalled`, and `failed` with a reason the screen can
show (`offline`, `gitHubRefused`, `signInFailed`, `otherAccount`, `tryLater`,
`server`, `notSaved`, `notLinked`). The screens are #110 (onboarding) and
[GitHub accounts](../../Shipped/Features/Accounts/README.md) in Settings (#104).

**Reauthorize** (`reauthorize(_:)`) runs only the sign-in, for an account already
linked, and is never part of setup. With a working key here it calls the Worker's
refresh, which keeps that key; without one it connects, which adds a key and cuts no
other device off. Either way this device ends up with its own token. It first asks
GitHub whose token the sign-in gave (`GET /user`): signed in as another account,
it stops before calling the Worker, so nothing changes. Nothing says which device
connected first.

**Remove** (`AccountRemoval`, or `GitHubConnect.remove`) asks nothing:
`DELETE /accounts/:id` deletes every key, link and log row on the Worker, then the
key (everywhere, through iCloud Keychain), this device's token, and the account's
entry, which stays marked removed so the removal wins when devices merge. Commits
it counted stay in history and today's count doesn't move, because a commit counts
if its account was linked when it arrived. With no answer from the Worker nothing
changes and the user can try again, and the same when the keychain can't be read
(`keychainUnavailable`): deleting a key it couldn't read would lose the only way to
remove the account from the Worker.

**How a removal reaches the Worker.** A device with the account's key removes it
there at once. A device without one (iCloud Keychain off, or the key not arrived
yet) can only mark the account removed in the synced settings, so the first device
that holds the key finishes it (`AccountRemoval.finish`, #389): `PushRegistration`
runs it with every check (app open, coming back, a settings change, such as the
removal arriving through iCloud). It calls `DELETE /accounts/:id` with the key, then
deletes the key and this device's token. `badLinkKey` or `notFound` means another
device finished it first; any other failure but `conflict` (below) leaves the key and
is tried at the next check. Only while this device's settings still mark the account
removed: an account linked again here, or whose linking again has synced here, is
never deleted, and the key and token of linking it again during the call stay on this
device.

A device finishes a removal at once with the key it held when it first saw the
removal. A key that came later, or replaced that one, may be the key of linking
the account again on another device, ahead of the settings that say so, so it
waits a day (`laterKeyWait`) before finishing the removal. What each device has
seen is kept in the app's own defaults (`RemovalState`), with a hash of the key,
never the key, and saved before the Worker is called. A removal whose time moved
(two devices' removals merging) stays the same removal.

This device's settings may not say yet that the account was linked again elsewhere,
while it still holds a key the Worker accepts. So finishing sends the removal's time,
and the Worker answers `conflict` and deletes nothing if the account was connected
after it (#419). The key and token stay, since they are the linked account's, and the
device asks again a day later, unless the settings that say so arrive first. A removal
the user makes on this device sends no time, so it always deletes.

The removal's time is this device's clock and the connection's is the Worker's, so a
clock that is wrong by longer than the time between the two gives the wrong answer.
A removing device whose clock is ahead can get an account just linked again deleted (#544).
That, and a Worker too old to check, is why a later key still waits its day.

Not covered: a refusal the settings never catch up with, so the account stays on the
Worker while the app shows it removed. That takes a connect on a device that hadn't
heard of the removal, a connect whose answer was lost, or a wrong clock (#515), or a
second removal merged with an older one (#513). Linking and removing the account again
clears it.

At launch, `PushRegistration` also deletes 0.1's single GitHub token pair, which
nothing reads now.

## Registering

`DeviceRegistration` sends `POST /device/register` with this device's ID, push
token, push environment and one key per linked account (at most 10). It registers
when the push token, the set of keys or the environment changed, and at app open
when the last registration is a day old. `PushRegistration` (in
`Shipped/Services/`) runs it at launch, when the app comes back, when APNs gives a
token, when the settings change (accounts arriving through iCloud may bring keys)
and after connecting or removing.

- **The environment** is read from the app's provisioning profile
  (`ProvisionedPushEnvironment`): `development` is the sandbox, `production` is
  production, and a build without a profile is production on a device and the
  sandbox in the simulator.
- **A refused key**: `needsReconnect` or `appNotInstalled` marks the account in
  the synced settings, since it is GitHub's verdict, and once the account works
  again (reconnected here or on another device) the same keys are sent again; `badLinkKey` is kept on this device only, and the
  account is offered for reauthorizing here.
- **A key that hasn't arrived** (iCloud Keychain off or slow): after five minutes
  the account is offered for reauthorizing here.
- **A failure** is tried again after 30 seconds, doubling to an hour, or after the
  Worker's `retryAfter`. A change is tried at once, and so is a failure when the
  user asks (`.userAsked`, from `PushRegistration.tryAgain()` on Today's card,
  #123), unless the Worker asked to wait: for as long as any error's `retryAfter`
  said, or until the retry time of a rate limit that came without one
  (`waitAskedUntil`); a change held back is sent when that wait ends
  (`nextWake`). `PushRegistration.status` carries the failures in a row and the accounts
  to reauthorize, for #123 and #104. The last refusal is also in `DeviceMarkers`.
- **No key left**: a device that registered before is taken off the Worker
  (`DELETE /device/:pushToken`).

## Refreshing

`AccountRefresh` runs about daily, and at once for an account whose username a push
or the log changed, on a device that holds that account's token. It renews the token
if it is close to expiring, then calls `POST /accounts/:id/refresh`, so a renamed
account or a new installation is picked up. A token that expired or was revoked
stops it quietly, until the next day's try; nothing locks. No answer while renewing
the token is tried again next time. `needsReconnect` or `appNotInstalled` marks the
account with that state. An account marked `appNotInstalled` is still refreshed, so
installing the App again makes it work without connecting again.

## The Worker client

`WorkerClient` (in `Shared/Backend/`) sends every call with App Check, carries link
keys in the `Shipped-Link-Keys` header, never in a URL, and turns the contract's
error body into `WorkerError` (`.worker(body, status)` with its `code` and
`retryAfter`, or `.unreachable`).

## Tests

`SharedKitTests/Accounts/` covers the calls, the keychain items' attributes, the
registration rules, refresh and removal, over a store in a temporary folder with the
Worker and the keychain faked where they aren't the subject. `ShippedTests/Connect/`
covers each connect and reauthorize outcome with the web sheet and the Worker faked.
`KeychainTests` check the attributes each item is written with.
`ShippedTests/Accounts/KeychainReadBackTests` read items back from the real keychain,
inside the app, which the `test` lane signs for that (see "Running tests" in
`ios/README.md`). They empty the keychain items they use, so they skip on a real
device.

Not checked in the simulator: iCloud Keychain carrying a key to a second device
(#131).
