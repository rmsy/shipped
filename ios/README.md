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

The **Family Controls (Distribution)** entitlement is approved for
`me.isaacmoore.shipped`.

1. Generate an **APNs auth key** (`.p8`) in App Store Connect → Keys. Re-use
   the same key in the Cloudflare Worker (`APNS_AUTH_KEY_P8`).
2. Create the **App Group** `group.me.isaacmoore.shipped` and enable it on
   all 5 app IDs.
3. Enable **Push Notifications**, **Family Controls**, and **Keychain
   Sharing** capabilities on the relevant app IDs (the entitlement files in
   this repo declare them; the Apple Developer portal needs the same flags).

## Running tests

```sh
bundle exec fastlane test   # xcodebuild test via scan
```

Or open the project and run the `SharedKit` scheme — all unit tests live in
`SharedKitTests/`.
