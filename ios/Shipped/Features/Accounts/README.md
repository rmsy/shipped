# GitHub accounts

Settings' list of linked GitHub accounts (#104), from the "GitHub accounts",
"Account added", "Remove an account" and "One account needs reconnecting"
boards. All copy is a placeholder until Isaac approves it (#129).

## What it shows

`AccountsList.rows` (pure) lists every linked account, in the order they were
linked, with one of:

- **What it shipped today**: the weights of today's counted commits it is one
  of the accounts of (`Filters.accounts`, so co-authored commits only while they
  count). A commit two linked accounts share shows in both rows and counts once
  toward the goal.
- **Not connected, Reconnect**: GitHub stopped answering for it
  (`needsReconnect`, synced). Reconnect runs the sign-in for that account
  (`reauthorize`), which suggests its username and stops if another account
  signs in, so it can't link a different account by mistake. When the App is
  no longer installed for it, the whole connect step follows, which installs
  it. The other accounts keep counting and nothing else in
  the app changes; only when every account needs reconnecting does the app show
  "Reconnect GitHub" in place of the tabs (#123).
- **Not connected, Reauthorize GitHub**: its key was refused here or hasn't
  arrived on this device (`PushRegistration.Status.reauthorize`). Reauthorize
  runs only the sign-in, here. The copy is the same on every device and never
  says which one connected first. Reconnect wins when both apply.

## Actions

Each row opens a menu with "Remove account", which asks once (a system alert:
its commits stop counting on all devices and history stays) and then removes
the account everywhere. "Add account" runs the connect step and ends on
`AccountAddedScreen`; an account already linked says so and changes nothing.
Removing the last account is allowed: the app then shows "GitHub isn't
connected" in place of the tabs, and nothing locks.

One action runs at a time. `AccountsResult.after` turns its outcome into what
the screen shows: the "added" page (only for an account that wasn't linked
when the action started), nothing (cancelled, or the row simply changes), or a
notice for each failure the connect step or a removal can give, with "Try
again" (after a failed add, "Add account" is the way to try again). VoiceOver moves to the notice when it shows.

## The connect step behind it

The screen asks `GitHubAccounts` (`Shipped/Services/GitHubAccounts.swift`, shared
by every connect screen, #395), from the environment or
`AppModel.gitHubAccounts`:

- `LiveGitHubAccounts` is `GitHubConnect.live` with the app's Worker client, and
  `PushRegistration`'s accounts to reauthorize.
- `FakeGitHubAccounts` (debug builds) runs on fixture data and writes through
  the model: adding links "mona-oss", then says it is already linked;
  reauthorizing makes the account work again; removing marks it removed. It
  can answer failures first, as `AccountsScene` has it do.
- `ConnectFailureText` has the message for each way connecting can fail, the same
  on every connect screen. Its strings are in this folder's catalog.

## Scenes and tests

| Scene                  | Fixtures                                                | Starts with                          |
| ---------------------- | ------------------------------------------------------- | ------------------------------------ |
| `accounts`             | `twoAccounts`, `accountToReconnect`, `reconnectGitHub` | the fixture's accounts               |
| `accountsReauthorize`  | `twoAccounts`                                           | the second account to reauthorize    |
| `accountsConnectFails` | `twoAccounts`                                           | the first add offline                |
| `accountsRemoveFails`  | `twoAccounts`                                           | the first removal unanswered         |
| `accountAdded`         | `twoAccounts`                                           | the "added" page alone               |

`ShippedTests/Accounts/` covers the rows, each outcome and the fake;
`ShippedUITests/Accounts/` drives each scene, and removes the last account in
the whole app.

Not checked in the simulator: the real GitHub web sheet and the Worker
(#102's own tests fake them too).
