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
`SHIPPED_TEST_DESTINATION` when it is set, as CI does.

| Target           | What it tests                                       | Scheme           |
| ---------------- | --------------------------------------------------- | ---------------- |
| `SharedKitTests` | SharedKit, with no host app                         | `Shipped`        |
| `ShippedTests`   | the app target, hosted in the app                   | `Shipped`        |
| `ShippedUITests` | the app through XCUITest, with `Shipped.storekit`   | `ShippedUITests` |

`ShippedUITests/Shipped.storekit` is the StoreKit test file: the
`ShippedUITests` scheme runs the app with it, so purchases never reach the
App Store.

## Design system

Screens draw only with the design system (#87), never with a colour, size or
font of their own. It follows the approved design reference and Apple's HIG.

- **Colours** live in SharedKit (`Shared/DesignSystem/ShippedColor.swift`), so
  the shield and the widgets share them. Each has a light, dark and Increase
  Contrast value. Use them as `.foregroundStyle(.textPrimary)`,
  `.background(.brand)`, or `ShippedColor.brand.uiColor` in UIKit. Orange is
  `brand` as a fill with `onBrand` (black) type on it; orange type on the
  screen's background is `brandText`, which is darker in light mode.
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
- `ShippedTests/DesignSystem/` checks every text colour against its
  backgrounds at 4.5:1 and lays out every part at the largest text size.

The 0.1 palettes, ring and year grid in `Shipped/DesignSystem/Legacy/`,
`Shared/DesignSystem/Palette.swift` and `Shared/DesignSystem/CommitGridData.swift`
stay only until the 0.1 screens are gone (#151). Nothing new uses them.
