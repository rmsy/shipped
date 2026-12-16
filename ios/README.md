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

Both run on this checkout's own simulator (`scripts/ios-sim.sh`), or on
`SHIPPED_TEST_DESTINATION` when it is set. CI makes its simulator with the
same script and slims it with simslim.

CI builds first, so it can cache what it built, and then tests without
building:

```sh
bundle exec fastlane build_for_testing           # the app and every test bundle
bundle exec fastlane test without_building:true  # then a lane, with no build
bundle exec fastlane uitest without_building:true
```

| Target           | What it tests                                       | Scheme           |
| ---------------- | --------------------------------------------------- | ---------------- |
| `SharedKitTests` | SharedKit, with no host app                         | `Shipped`        |
| `ShippedTests`   | the app target, hosted in the app                   | `Shipped`        |
| `ShippedUITests` | the app through XCUITest, with `Shipped.storekit`   | `ShippedUITests` |

`ShippedUITests/Shipped.storekit` is the StoreKit test file: the
`ShippedUITests` scheme runs the app with it, so purchases never reach the
App Store.

### Accessibility audit

`ShippedUITests/Accessibility/EverySceneAuditTests.swift` runs Apple's
accessibility audit (`performAccessibilityAudit`, every type) on every scene
in `SceneRegistry`, on each of its fixtures, at the default text size and at
the largest accessibility size. It reads the scenes from the `-scenes` list
and opens each alone with `-scene`, so a new scene is audited without
changing the test. A scene still showing its `ScreenStub` is skipped. The
audit sees only what is on screen, and it can't judge whether VoiceOver
reads a screen in a sensible order or says something useful: check that by
hand.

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

## Design system

Screens draw only with the design system (#87), never with a colour, size or
font of their own. It follows the approved design reference and Apple's HIG.

- **Colours** live in SharedKit (`Shared/DesignSystem/ShippedColor.swift`), so
  the shield and the widgets share them. Each has a light, dark and Increase
  Contrast value. Use them as `.foregroundStyle(.textPrimary)`,
  `.background(.brand)`, or `ShippedColor.brand.uiColor` in UIKit. Orange is
  `brand` as a fill with `onBrand` (black) type on it; orange type on the
  screen's background is `brandText`, which is darker in light mode. The
  flame's fire ramp (`ShippedColor.fire`, nine steps) and its glow
  (`fireGlow`) are the same in every appearance.
- **Type, spacing, radii and motion** live in the app
  (`Shipped/DesignSystem/Foundations/`): `.shippedFont(.display)`,
  `Spacing.screen`, `Radius.card`, `.shippedAnimation(Motion.fill, value:)`.
  Every text style scales with Dynamic Type, and every animation has its
  Reduce Motion alternative.
- **Parts** (`Shipped/DesignSystem/Components/`): the buttons
  (`.buttonStyle(.shippedPrimary)`, `StackedButtons`), `ShippedList` with
  `ValueRow` and `DetailRow`, `MessageCard`, `BigCount` and `GoalFill`,
  `StreakCount`, `HistoryCell`, and the commit-grid mark (`GridMarkView`, or
  `GridMark.shieldIcon()` for the shield) from SharedKit. Each has previews in
  light, dark and the largest accessibility size, and `DesignSystemGallery`
  shows them all on one page in debug builds.
- **The dot field** (`Shipped/DesignSystem/DotField/`, #107): the
  onboarding's dots, ported from the onboarding prototype.
  `DotField(shape: .lock(fill: 1.0 / 3))` forms a number, a silhouette, the
  paywall's commit grid or the week, in the foreground style unless given a
  `tint`, and flies to the next shape it is given (it cross-fades under Reduce
  Motion). It fills the space offered and scales
  the prototype's 390-point phone to it. `DotFieldGallery` steps through every
  shape and move in debug builds (`-scene dotField` opens it);
  `ShippedTests/DotField/` pins each layout.
- `ShippedTests/DesignSystem/` checks every text colour against its
  backgrounds at 4.5:1 and lays out every part at the largest text size.

## App shell

`Shipped/App/` holds the app's frame (#88). Screen tickets fill in their own
folder under `Shipped/Features/` and never edit the shell, except for their
lines in `SceneRegistry.swift`.

- **What shows first** is decided in one place, `FirstScreen.decide`: setup
  not finished on this device shows onboarding, unless iCloud brought an
  account another device connected, which shows the second-device flow;
  otherwise the three tabs. A flow stays until it calls
  `AppModel.finishSetup()`. While a problem applies (`Problem.current`:
  Screen Time off, no GitHub account, every account to reconnect), its
  screen shows in place of the tabs.
- **The model.** `AppModel` reads everything screens need from the store and
  reloads when the store changes. Its `now` moves on at each quarter hour and
  at today's end, so screens keep up with the time while the app stays open.
  Read the time from `model.now`, never `Date()` or a screen's own
  `TimelineView`, so a fixture's clock stays fixed. Screens take it with
  `@Environment(AppModel.self)`, read its values, and write with
  `model.save(_:)`; they never touch storage or the network. Values worked
  out by a SharedKit function that is still a stub (today's count, the
  streak, the pass) are `nil` until that ticket lands. The live source,
  `StoreSource`, reads and writes the shared store (`SharedStore`) and
  reloads the model on its `didChange`, from the app or an extension.
- **Routes.** `Route` names every pushed or presented screen. A screen opens
  one with `@Environment(Router.self)` and `router.show(.settings)`, and
  closes it with `router.dismiss()`; the route decides whether it is pushed,
  a sheet or full screen, and `RouteScreen` maps it to the feature's view.
- **Fixtures** (`Shipped/App/Fixtures/`, debug builds only): named data for
  every state a screen draws, all on Thursday, December 17, 2026 at 2:00 PM.
  A ticket that needs another state adds a case to `Fixture`.
- **Cards on Today.** Today has one slot under its header and shows one card
  at a time, the most urgent (`TodayCardOffer.Urgency`: action, then
  attention, then notice; the first listed wins a tie). A feature with a
  card adds one line to `TodayCardSources.all` in
  `Features/Today/TodayCardSlot.swift`: a function from the model to its
  offer, or `nil`.
- **Remote Config, analytics and haptics** go through
  `Services/RemoteFlags.swift` (typed keys, in the environment),
  `Services/Analytics.swift` (typed events that can carry no names or
  emails) and `Services/Haptics.swift` (`.haptic(.goalMet, trigger:)`).

### Opening one screen

In a debug build, launch arguments open any registered screen alone, on a
fixture, with no onboarding and no network:

| Arguments | Opens |
| --- | --- |
| `-scene today -fixture goalMet` | that scene on that fixture (the scene's first fixture if none is named) |
| `-fixture secondDevice` | the whole app on that fixture |
| `-scenes` | the list of every scene and fixture, to open one from |

In Xcode, add them under the scheme's Run > Arguments; from the command line,
`xcrun simctl launch "$(scripts/ios-sim.sh)" me.isaacmoore.shipped -scene today -fixture goalMet`.
A preview does the same with `.onFixture(_:)`. Fixtures exist in debug
builds only, so wrap such a preview in `#if DEBUG`, or the Release build
fails:

```swift
#if DEBUG
#Preview { TodayScreen().onFixture(.threeOfFive) }
#endif
```

A screen registers in `Shipped/App/SceneRegistry.swift`, one line with its
name, its ticket and the fixtures it should open on.
`ShippedTests/App/SceneRenderTests.swift` renders every registered scene on
each of its fixtures, at the default text size in light and the largest
accessibility size in dark, in seconds, so a new line is tested without
changing the test. The UI tests in `ShippedUITests/Scenes/` launch the app
only a few times: one scene alone, and each first screen.

## Widgets

The `Widgets` extension holds every widget, one folder per ticket
(`Extensions/Widgets/LockScreen/` is #126), each listed in
`WidgetsBundle.swift`. Widgets read the shared store only: no network, no
Firebase, no Sentry.

- **What they show** comes from `WidgetModel` in SharedKit
  (`Shared/Widgets/`): today's progress toward the goal, the streak, and
  whether it is a day off, setup isn't finished or the subscription ended.
  `WidgetInput.read(from:)` reads what it needs, and
  `WidgetModel.timeline(_:from:timeZone:)` gives the entries for now and for
  when today ends, so a widget moves to the next day on time by itself.
- **Reloading.** `WidgetRefresh.install(on: store)` reloads every widget
  after a write that changes what they show (today's progress, the goal, the
  kind of day, the lock's reason). It runs in the process that wrote, so
  every process that writes the store installs it once, right after opening
  the store.
- **Tapping** opens `WidgetLink.today`; the app handles it from #201.
  Timelines also refresh hourly, in case a writer didn't reload them.
- **Previews** of every size and state are in each widget's folder; step
  through the timeline in the canvas.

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
