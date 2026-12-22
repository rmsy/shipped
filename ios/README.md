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

## Running tests

```sh
bundle exec fastlane test     # builds every target, runs SharedKitTests and ShippedTests
bundle exec fastlane uitest   # runs ShippedUITests
```

Both run on the simulator this checkout holds from the shared pool (`scripts/ios-sim.sh`; see "Simulators" below), or on `SHIPPED_TEST_DESTINATION` when it is set. CI gets its simulator from the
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
`uitest` lane skips it, and the `audit` lane runs it and its own tests.
A pull request that adds or changes a screen runs it for its scenes before it is marked ready (the "Verify" step of the `ticket` skill, `.claude/skills/ticket/SKILL.md`).
Name the scenes, or leave them out to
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

## Simulators

Simulators come from a pool, `Shipped-sim-1`, `Shipped-sim-2` and so on, that every checkout shares, one checkout at a time.
Claude Desktop asks Isaac before Claude first drives a simulator and remembers his answer by its UDID, so a reused simulator never asks again.

- `scripts/ios-sim.sh` prints the UDID of this checkout's simulator (`--name` prints its name), taking a free one or adding one to the pool.
  Ask it each time rather than reusing an old answer: a simulator left shut down and unasked for two hours can go to another checkout.

- Use that simulator for `simctl` install, launch, push and screenshot, and name it when you use Claude's simulator tools, never the one that happens to be booted: other sessions are using theirs at the same time.
  It may still have another checkout's build installed, so install yours first.

- Never delete or recreate a pool simulator, which would bring the prompt back.
  `scripts/ios-sim.sh --release` gives yours back early.

- The `SessionStart` hook (`.claude/hooks/worktree-bootstrap.sh`) gives back the simulators of worktrees that are gone.

- **Shared, so one session at a time**: the Simulator app's window (clicking through UI) and Isaac's phone.
  Screen Time shielding only works on a real device.
  Ask Isaac before using either.

**simslim** keeps those simulators light enough to run several at once.
When it is installed (`brew install mobai-app/tap/simslim`), `scripts/ios-sim.sh` slims each simulator it adds with the profile in `ios/simslim.json`, which keeps Screen Time (`family`), push (`com.apple.apsd`) and StoreKit (`com.apple.storekitd`, for the paywall's UI tests) running.
CI's iOS jobs make and slim theirs the same way.

- A pool simulator slimmed before StoreKit was kept needs `simslim on <udid> --preserve-boot-state --profile ios/simslim.json` again (or, while booted, `simslim enable <udid> com.apple.storekitd`).

- If a test needs a service the profile turns off, `simslim enable <udid> <category>` turns it back on for that boot; add it to the profile only if every ticket needs it.

- If simslim still can't fit the simulators Isaac needs, the next thing to try is attrapp (github.com/everlof/attrapp).

## Where each part is documented

Each part's docs sit in its own folder, in `Shipped/Features/<Feature>/`, `Shared/<Module>/` or `Extensions/<Extension>/`.
A `README.md` there has that part's decisions, reasons and traps, and a short `CLAUDE.md` has the rules a session working there must not break.
`git ls-files 'ios/**/README.md' 'ios/**/CLAUDE.md'` lists them; nothing else does, so a new one adds no line here.

A ticket does not describe its change in either file: see "Docs say what the code can't" in the root `CLAUDE.md`.
This file keeps only what spans the whole app: setup, signing, releasing, tests and the conventions below.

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
