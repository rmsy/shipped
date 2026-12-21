# Second device

Paths are from `ios/`. Built in #106, from the boards DeviceWelcome and
DeviceFinish.

The shell shows `SecondDeviceFlow` when this device hasn't finished setup and
iCloud brought an account another device connected (`FirstScreen.decide`). It
asks only for what stays on each device, then calls `AppModel.finishSetup()`.
Until then `LockEnforcer` has no finished setup here, so nothing locks on this
device; the user's other devices keep working.

- **Welcome back** opens the first time. Its button starts the first step not
  done yet, and "Start fresh instead" asks first.
- **The steps** are onboarding's own Screen Time and Choose apps
  (`ScreenTimeStep`, `ChooseAppsStep`, #111), shown as they are with
  `\.onboarding` set to move this flow on, and Back to finish setup. A step
  already done on this device is skipped. When both are done, setup
  finishes and the tabs show.
- **Finish setup** opens from then on, until setup is finished: a checklist
  of the two steps, the button for the next one, and a line saying nothing
  locks until then.
- **Never asked here**: GitHub (link keys arrive through iCloud Keychain; an
  account whose key hasn't arrived offers Reauthorize on its own row, #104),
  notifications ("notify on this device" stays off, so two devices don't
  both alert, and no prompt shows), and the subscription (read from the
  store account; if it has ended, the shell shows Subscription ended, #124).
- **Start fresh**, once confirmed, sets the synced start-fresh marker
  (`SyncedMarkers.startFresh`, #105) to today, which hides the history
  before it on every device: the lock's day closer, every screen
  (`AppModel.days`) and the widgets (`WidgetInput`) leave those days out.
  It keeps linked accounts, marks onboarding's steps before the goal as
  done (`StartingFresh.skippedSteps`) and shows `OnboardingFlow` in place
  of this flow, from the goal to Go ship.
- **A different iCloud account**: when sync reports `differentAccount`, the
  flow first asks whether to merge this device's data into the account it
  is signed in to now (`AppModel.mergeICloudAccounts()`). Not now goes on
  working alone, and the flow asks again on its next launch. Once setup is
  finished only Settings can offer the merge (#406).
- **The wait for iCloud** (`ICloudWait`): the shell wraps onboarding in it.
  On a device where onboarding hasn't started, it shows "Checking iCloud…"
  until iCloud's first answer (`AppModel.ICloudSync.hasAnswered`, set by
  `CloudSync` once a first sync has fetched and merged what iCloud holds, or
  once it knows this device works alone) or for 5 seconds at most
  (`ICloudWaitRule.limit`). If the answer brought the user's data, the
  shell turns to this flow and onboarding never shows.

What the flow saved (welcome answered, started fresh) is kept in this
device's defaults (`SecondDeviceProgressStore`), apart on fixture data.
The pages, the rules and the model are tested in
`ShippedTests/SecondDevice/`; `ShippedUITests/SecondDevice/` walks them with
iOS's prompt and picker faked.

Strings that name the device vary by device in `SecondDevice.xcstrings`
("this iPhone", "this iPad").

## Scenes

| Scene | Shows |
| --- | --- |
| `secondDevice` | welcome back |
| `secondDeviceFinish` | finish setup, as after welcome back |
| `secondDeviceOtherICloud` | the different iCloud account question |
| `iCloudWait` | a first launch where iCloud answers after 3 seconds with the user's data |
| `iCloudWaitNothing` | a first launch where iCloud never answers: onboarding after the wait |

`-fixture secondDevice` opens the whole app on this flow.
