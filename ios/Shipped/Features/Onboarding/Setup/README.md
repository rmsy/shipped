# Onboarding steps 9 to 11: Screen Time, apps and notifications

Paths are from `ios/`. Built in #111, from the boards Onboard09 to Onboard11.

`Shipped/Features/Onboarding/Setup/` holds three steps, registered in
`Flow/OnboardingSteps.swift`:

- **Screen Time** (`ScreenTimeStep`): says what is about to be asked, then
  shows Apple's prompt (Family Controls, for this device's own user). Once
  access is allowed it saves `DeviceSetup.screenTimeAllowed` and finishes.
  Declined, the step says so and offers Try again and Open Settings; it
  never goes on without access, and it goes on by itself if access was
  turned on in Settings meanwhile. The flow skips this step once access is
  allowed, going back too.
- **Choose apps** (`ChooseAppsStep`): Apple's picker for apps, categories
  and websites, opening on this device's earlier picks. What is picked is
  saved in `DeviceSetup.appSelection` (this device only) and the step
  finishes. If the picker closes with nothing picked, the step says
  nothing will lock and offers Continue without apps as a second tap.
  Cancel, or Done with no change, picks nothing new and leaves the step
  as it was; back on the step with apps picked before, Keep these apps
  goes on with them. A pick or an answer that can't be saved leaves the
  step on screen to try again.
  Nothing locks here: the lock first runs once the paywall finishes setup.
- **Notifications** (`NotificationsStep`): Every commit, Only big moments
  (chosen to start) or Never, with a preview of what each puts on the Lock
  Screen, drawn with the app's icon as the shield's tile draws it (the
  commit-grid mark on the brand orange). Continue turns `notifyOnThisDevice`
  on, since this is the first device, then saves the choice to the synced
  `UserSettings.notifications` through `NotificationService.choose(_:)`
  (`chooseInOnboarding(_:)`, #313). A choice that notifies shows Apple's
  prompt first, which iOS shows once; declined, the choice is still saved,
  without comment, and only this device stays quiet (Isaac's ruling of
  December 18, 2026). Never asks nothing.

The three share `SetupScaffold`, the headline over the step's content in
the onboarding frame (`OnboardingScaffold`: buttons pinned at the bottom,
ending the page at accessibility text sizes); steps 9 and 10 add the dots,
sized as every onboarding step's are, and a line under them with
`SetupPage`. At accessibility text sizes the dots go, the notification
previews stack their parts, and the choices put their mark above the words,
so the words have the width and none breaks. `NotificationStepRules` and `PreviewNotice.notices` hold what
step 11 shows, tested in `ShippedTests/Onboarding/SetupStepTests.swift`.

## Using the steps outside the flow

Screen Time and Choose apps don't depend on the flow, so the second-device
flow (#106) can show them as they are. Each finishes by calling
`onboarding.finish()`; set `\.onboarding` to be told:

```swift
ScreenTimeStep()
    .environment(\.onboarding, OnboardingActions { next() })
```

## iOS's prompts on fixture data

Steps 9 and 10 ask iOS through `SetupSystem` (`AppModel.setupSystem`);
step 11 asks through the notification service's system
(`AppModel.setupNotificationSystem`). On fixture data (previews, the scene
launcher, UI tests) fakes stand in: their prompts are alerts worded like
Apple's and marked as a demo, and the app picker is a sheet with Pick apps
and Done (nothing picked). Step 11's fake (`FakeNotificationSystem`)
starts not asked, as on a new install, and like iOS asks once per launch.

`-scene onboardingSetup` runs the three steps one after the other outside
the flow, then lists what they saved; `ShippedUITests/Onboarding/SetupTests.swift`
drives it. The flow's own UI test gets past the fakes with these steps'
lines in `OnboardingWalk.finishes` (`ShippedUITests/Onboarding/OnboardingWalk.swift`).
The real prompts and picker can only be checked on a phone (#134).
