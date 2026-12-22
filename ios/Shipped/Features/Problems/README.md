# When something is off

Paths are from `ios/`. Built in #123, from the boards OffReconnect, OffNoApp and
OffScreenTime.

Whenever Shipped can't do its job, it says what is wrong and offers the one
action that fixes it. Each state comes from the data alone, so it goes by itself
once its cause does.

## Screens, in place of the tabs

The shell picks the problem (`Problem.current` in `App/FirstScreen.swift`: Screen
Time off, then no GitHub account, then every account to reconnect) and shows
`ProblemScreen` in place of the tabs. A fix that works also goes back to Today.

| Problem | What locks | The button |
| --- | --- | --- |
| Reconnect GitHub: no linked account works | Apps stay locked | Reconnect GitHub: `GitHubConnect.reauthorize` for the first account that needs it |
| GitHub isn't connected: no linked account, or the App installed for none | Nothing | Connect GitHub: `GitHubConnect.connect`, which installs the App |
| Screen Time access is off | Nothing; days are judged as usual | Turn it back on: Apple's prompt; declined, Open Settings too |

- **The App installed nowhere** reaches the device as the account state
  `appNotInstalled` (#397), so it shows GitHub isn't connected and nothing locks
  (`LockDecision.installedAccounts`). An account the device still has as needing
  reconnecting can find this out only by reconnecting: when that answers that the
  App isn't installed, the page turns into GitHub isn't connected, and Connect
  GitHub installs it. The apps open once the device next hears the account's
  state, from its next registration or refresh. Accounts installed nowhere beside
  ones that need reconnecting show Reconnect GitHub, and the apps stay locked.
- **A failed connect** says why under the message (no connection, sign-in
  refused, another account, too many tries, the App not installed, anything else),
  in the words every connect screen uses (`ConnectFailureText`), and VoiceOver reads
  it out. The same button tries again. Closing GitHub's page says nothing.
- **Screen Time** (`ScreenTimeAccessCheck`, read by `StoreSource.refresh()`): on
  open and on each return to the foreground, once setup finished, iOS's answer is
  saved in `DeviceSetup.screenTimeAllowed` when it differs. It is read beside the
  catch-up, and the lock decides as soon as it saves a change, as well as after
  the catch-up, so neither waits on the other (#398). Access that seems gone is
  read again three times over about seven seconds, and saved as off only if every
  read agrees, since iOS can say "not determined" for a while after launch. iOS
  may keep saying "approved" to a running app after access is turned off in
  Settings, until it is relaunched; only a device can show it (#134).

## Cards on Today

Two problems leave Shipped working, so they take a card in Today's slot
(`ProblemCards`, listed in `TodayCardSources.all`) rather than a screen:

- **Picked apps unreadable** (a phone restored from a backup): the lock leaves the
  apps open with the reason `appsUnreadable` (`DeviceMarkers.lastLock`). The card
  is urgent (`action`); Pick apps opens Settings' Locked apps page, and it goes
  once the lock reads the new picks.
- **Registration keeps failing**: after three failures in a row
  (`PushRegistration.status.failures`, about three and a half minutes of
  retries), a quiet card (`attention`) with Try again, which registers at once
  (`PushRegistration.tryAgain`). It goes once a registration works.

## Fixtures and fakes

Each state has one fixture: `reconnectGitHub`, `gitHubNotConnected`,
`screenTimeOff`, `appsUnreadable` and `registrationFailing`. On fixture data
connecting and reconnecting use the connect screens' shared fake
(`FakeGitHubAccounts`, from `AppModel.gitHubAccounts`), trying the registration
again uses `FixtureProblemFixes` (`AppModel.problemFixes`), and Apple's prompt is
`FakeSetupSystem`'s. Each changes the fixture at once as the real one would change
the store. A registration error stands in for the failure count, which
only the live service keeps.

Tests: `ShippedTests/Problems/` for the rules and the fakes,
`ShippedUITests/Problems/` for each state and its exit.
