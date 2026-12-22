# Shipped — iOS

SwiftUI app that shields distracting apps until the user hits a daily GitHub
contribution goal.

## One-time setup

```sh
brew install xcodegen
cd ios
xcodegen                               # generates Shipped.xcodeproj
bundle install                         # installs fastlane
bundle exec fastlane setup             # fetches dev certs + profiles via match
open Shipped.xcodeproj                 # build + run on a real device
```

Everyday re-generation is safe: `xcodegen` regenerates the `.xcodeproj` in
place, preserving the on-disk source layout.

## Apple setup checklist

The **Family Controls (Distribution)** entitlement is approved. Apple grants
it per App ID, so the app and the three Screen Time extensions
(`shieldconfig`, `shieldaction`, `deviceactivity`) each need it. `fastlane
beta` stops if an App Store profile lacks it.

1. Generate an **APNs auth key** (`.p8`) in App Store Connect → Keys. Re-use
   the same key in the Cloudflare Worker (`APNS_AUTH_KEY_P8`).
2. Create the **App Group** `group.me.isaacmoore.shipped` and enable it on
   all 6 app IDs: the app, the three Screen Time extensions,
   `notificationservice` and `widgets`.
3. Enable **Push Notifications**, **Family Controls**, and **Keychain
   Sharing** capabilities on the relevant app IDs (the entitlement files in
   this repo declare them; the Apple Developer portal needs the same flags).
4. Enable **iCloud** with **CloudKit** on `me.isaacmoore.shipped` and give it
   the container `iCloud.me.isaacmoore.shipped`. `fastlane beta` stops if
   the App Store profile lacks it.

## Signing

Signing is manual, from fastlane match (`rmsy/shipped-certificates`), set per
configuration in `project.yml`:

| Configuration | Profiles | Identity | `aps-environment` |
| ------------- | -------- | -------- | ----------------- |
| Debug | `match Development <bundle ID>` | Apple Development | `development` |
| Release | `match AppStore <bundle ID>` | Apple Distribution | `production` |

After changing a capability on an App ID, regenerate its profiles with
`bundle exec fastlane regen_profiles` (both kinds), or pass
`type:development` or `type:appstore` for one kind.

## Releasing to TestFlight

Needs the App Store Connect API key in `ASC_KEY_ID`, `ASC_ISSUER_ID` and
`ASC_KEY_FILEPATH`, `sentry-cli` signed in (Release uploads its symbols to
Sentry and fails without them), and the app's record in App Store Connect.

```sh
cd ios
xcodegen
bundle exec fastlane regen_profiles type:appstore   # first time only: creates the distribution certificate and App Store profiles
bundle exec fastlane beta
```

`beta` fetches the App Store profiles, checks that they carry Family Controls
and production push, sets the build number to the latest TestFlight build plus
one, archives Release and uploads it. Then install it from TestFlight and run
the device checks on it.

A Release build registers a production push token. Until the Worker routes
each device by its push environment (#90), it sends to Apple's sandbox host
only, so a TestFlight build gets no pushes and its device row is deleted on
the first one.

Since the contract (#86) removed the 0.1 counting code, a build counts and
unlocks nothing until wave 1 fills the stubs it left (#94 to #105). For a
build that still works the 0.1 way, build from the commit before #86.

## Running tests

```sh
bundle exec fastlane test     # builds every target, runs SharedKitTests and ShippedTests
bundle exec fastlane uitest   # runs ShippedUITests
```

Both run on the simulator this checkout holds from the shared pool
(`scripts/ios-sim.sh`; see "Worktrees" in `CLAUDE.md`), or on
`SHIPPED_TEST_DESTINATION` when it is set. CI gets its simulator from the
same script and slims it with simslim.

CI builds first, so it can cache what it built, and then tests without
building:

```sh
bundle exec fastlane build_for_testing             # the app and every test bundle
bundle exec fastlane uitest without_building:true  # then a lane, with no build
bundle exec fastlane test without_building:true    # signs the build first, so run it last
```

| Target           | What it tests                                       | Scheme           |
| ---------------- | --------------------------------------------------- | ---------------- |
| `SharedKitTests` | SharedKit, with no host app                         | `Shipped`        |
| `ShippedTests`   | the app target, hosted in the app                   | `Shipped`        |
| `ShippedUITests` | the app through XCUITest, with `Shipped.storekit`   | `ShippedUITests` |

`ShippedUITests/Shipped.storekit` is the StoreKit test file, with both
plans (#51's product IDs; the yearly one with its free week): the
`ShippedUITests` scheme runs the app with it, so purchases never reach the
App Store, and the paywall's UI tests control it with an `SKTestSession`.

The `test` lane signs the app ad hoc, with no certificate or profile, so
`ShippedTests` has the app's entitlements: the keychain and the app group. The
other lanes build unsigned. `SharedKitTests` runs outside the app and never has
entitlements, so a test that needs them goes in `ShippedTests`.

### Accessibility audit

`ShippedUITests/Accessibility/EverySceneAuditTests.swift` runs Apple's
accessibility audit (`performAccessibilityAudit`, every type) on every scene
in `SceneRegistry`, on each of its fixtures, at the default text size and at
the largest accessibility size. It reads the scenes from the `-scenes` list
and opens each alone with `-scene`, so a new scene is audited without
changing the test. A scene still showing its `ScreenStub` is skipped, and
the recap's scenes are audited once they stop moving, since text partway
through a fade fails contrast. The audit sees only what is on screen, and it
can't judge whether VoiceOver reads a screen in a sensible order or says
something useful: check that by hand.

It takes minutes, so it isn't part of every pull request's checks: the
`uitest` lane skips it, and the `audit` lane runs it and its own tests. A
pull request that adds or changes a screen runs it for its scenes before it
is marked ready (CLAUDE.md, "Verify"). Name the scenes, or leave them out to
audit every scene, as the final audit (#58) does:

```sh
TEST_RUNNER_AUDIT_SCENES="today share" bundle exec fastlane audit
```

In CI, the same runs on demand on any branch: run the CI workflow by hand
(`workflow_dispatch`) with the scenes as its `scenes` input. It runs only the
`ios (audit)` job.

Each failure names the scene, the audit type and the element, by its
accessibility identifier or, when it has none, its label. Fix it when you
can. When you can't, file an issue and add an `AuditExemption` to
`ShippedUITests/Accessibility/AuditExemptions.swift`, naming the scene, the
audit type, the element, the reason and the issue. The element is a regular
expression for its identifier, or its label when it has none, so `\d+`
covers a count whose label changes with the fixture. An exemption with no
issue fails the test. Remove the exemption with the fix.

`assertAccessible(app, scene:)` in `AccessibilityAudit.swift` runs the same
audit on whatever a UI test is showing, such as a sheet a flow opens.

## Where each part is documented

Each part documents itself in a `README.md` in its own folder.

- [App shell](Shipped/App/README.md): what shows first, `AppModel`, routes,
  fixtures and opening one screen.
- [Design system](Shipped/DesignSystem/README.md), and its
  [dot field](Shipped/DesignSystem/DotField/README.md).
- [Onboarding](Shipped/Features/Onboarding/README.md): the flow, and how a
  step plugs into it.
- [Onboarding's GitHub, goal, promise and days steps](Shipped/Features/Onboarding/Goal/README.md).
- [Onboarding's Screen Time, apps and notifications steps](Shipped/Features/Onboarding/Setup/README.md).
- [Second device](Shipped/Features/SecondDevice/README.md): welcome back, finish
  setup, start fresh, and the wait for iCloud before onboarding.
- [Paywall and subscriptions](Shipped/Features/Paywall/README.md): the
  subscription state in the store, the paywall and the trial reminder.
- [Subscription](Shipped/Features/Subscription/README.md): a payment
  problem, "Subscription ended" and Settings › Subscription.
- [Recap](Shipped/Features/Recap/README.md): when the recap plays, and the
  pages after the goal.
- [Today](Shipped/Features/Today/README.md): cards on Today.
- [Cards](Shipped/Features/Cards/README.md): commits that didn't count, the
  GitHub outage banner and messages for every user, from Remote Config.
- [When something is off](Shipped/Features/Problems/README.md): the
  problem screens, their two cards on Today, and the Screen Time check.
- [Settings](Shipped/Features/Settings/README.md): its pages, how a change
  is saved, and the warning before one that locks apps again.
- [Notifications](Shipped/Features/Notifications/README.md): the style,
  this device's switch, asking iOS, and the note when they're off there.
- [Help and feedback](Shipped/Features/Help/README.md): what a feedback
  email carries, and what it never does.
- [GitHub accounts](Shipped/Features/Accounts/README.md): the list in
  Settings, adding, removing, reconnecting and reauthorizing.
- [Lines on Today](Shipped/Features/Motivation/README.md): the picker, its
  lines and quotes, and which are approved.
- [Emergency pass](Shared/Pass/README.md): the rules, ending it, and the
  Live Activity's data; its [screen](Shipped/Features/EmergencyPass/README.md).
- [Lock](Shared/Lock/README.md): the lock decision, closing missed days,
  the shield and the day-end schedule.
- [Ingest](Shared/Ingest/README.md): taking in commits from a push, the
  catch-up from the Worker's log and background refresh.
- [Accounts](Shared/Accounts/README.md): connecting GitHub, link keys and
  tokens, registering this device, refreshing and removing an account.
- [Backend](Shared/Backend/README.md): which Worker and GitHub App a build
  talks to, and App Check's debug tokens.
- [Backfill](Shared/Backfill/README.md): reading GitHub with this device's
  token: the goal step's 28 days, holes the Worker's log can't fill, and the
  repo list.
- [Widgets](Extensions/Widgets/README.md).
- [iCloud sync](Shared/Sync/README.md): records, merge rules and
  `CloudSync`.

A ticket that adds or changes a part writes its docs in that part's folder,
in `Shipped/Features/<Feature>/`, `Shared/<Module>/` or
`Extensions/<Extension>/`, creating the `README.md` if there isn't one, and
adds one line here when it creates one. This file keeps only what spans the
whole app: setup, signing, releasing, tests and the conventions below.

## Strings and formatting

No user-facing string is hard-coded. Each feature folder has its own String
Catalog, named after the folder (`Features/Today/Today.xcstrings`), so two
tickets never edit the same catalog; the shell's is `App/App.xcstrings`.
Name the catalog as the table, and give every string a comment that says
where it shows:

```swift
Text("Go ship!", tableName: "Today", comment: "Today, before the goal is met.")
String(localized: "Reconnect GitHub", table: "Problems", comment: "Button on the reconnect screen.")
```

A folder split between tickets (Onboarding's steps) gets one catalog per
ticket's folder, such as `Onboarding/Practice/OnboardingPractice.xcstrings`.
Debug-only screens use `Text(verbatim:)`.

Dates, times, numbers and plurals always come from the locale, never from a
pattern of our own:

- **Counts and plurals**: interpolate the number into the string
  (`Text("\(count) more commits", tableName: "Today", comment: …)`) and give
  the catalog entry plural variations; never choose between two strings in
  code. `DesignSystem.xcstrings`' "of %lld commits" is an example.
- **Numbers**: `Text(total, format: .number)` (1,482 in English, 1.482 in
  German).
- **Dates and times**: `Text(date, format: .dateTime.weekday(.wide))` for
  "Thursday", `.dateTime.hour().minute()` for a time, so the 12- or 24-hour
  clock follows the user's setting. Read days through `AppModel.timeZone`,
  which a fixture fixes.
- **Durations**: `Duration.seconds(n).formatted(.units(allowed: [.hours, .minutes], width: .wide))`.
- **Lists**: `names.formatted(.list(type: .and))`.
