# Backend

The app's side of the Worker: `WorkerClient` and one file per group of calls
(see [Accounts](../Accounts/README.md#the-worker-client) for how a call is
sent), and which Worker a build talks to.

## Environments

`Environment.swift` (`BackendEnvironment`) is the one place that names the
Worker's address and the GitHub App's slug and client ID. Debug builds (from
Xcode) use staging, Release builds (TestFlight and the App Store) production.
`BackendEnvironment.current` is this build's; nothing chooses at run time, and
there is no `ios/project.yml` setting. The `-scenes` list in a debug build names
the environment in its first section. The privacy and support links stay on
production's site in every build. The two environments, and how staging is set
up, are in "Environments" in
[`worker/README.md`](../../../worker/README.md#environments).

### A Debug build over a TestFlight build

Both have the same bundle ID, so on one phone each replaces the other and finds what it left:

- **Kept apart:** link keys and GitHub tokens.
  Staging's are in keychain services of their own (`.staging` after production's name), so a Debug build can't read, replace or delete a production key, here or through iCloud Keychain.
  The device registers again with the Worker it moved to (see [Registering](../Accounts/README.md#registering)).

- **Shared:** the app group's store.
  A Debug build sees the accounts linked in TestFlight without their keys, and offers to reauthorize them, which connects them to staging.
  What it writes is still there when TestFlight is installed again.

- **Don't remove an account in a Debug build** on a phone that goes back to TestFlight.
  The store then says it was removed, and TestFlight, which has its key, finishes the removal on production and on the user's other devices.

- **Delete a Debug build from before #402** before installing a newer one.
  It registered its push token with production, which would keep pushing to it.

## App Check in Debug builds

Debug builds use Firebase's debug provider (`AppDelegate.swift`), Release builds
App Attest. Both environments check tokens against the same Firebase project, so
a registered debug token works against staging and production alike. To register
one for a new simulator or phone:

1. Run a Debug build on it, and find the line
   `[AppCheckCore][I-GAC004001] App Check debug token: '<uuid>'` in Xcode's console.
2. In the Firebase console, open App Check, then Apps, then the Shipped app's
   menu, then "Manage debug tokens", and add the UUID.

Deleting the app clears the token: the next launch logs a new one, which needs
registering again. A token is a credential: never commit one.
