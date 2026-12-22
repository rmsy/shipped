# Backend

The app's side of the Worker: `WorkerClient` and one file per group of calls
(see [Accounts](../Accounts/README.md#the-worker-client) for how a call is
sent), and which Worker a build talks to.

## Environments

`Environment.swift` (`BackendEnvironment`) is the one place that names the
Worker's address and the GitHub App's slug and client ID. Debug builds (from
Xcode) are to use staging, Release builds (TestFlight and the App Store)
production. Until `debugBuildsUseStaging` is on, every build uses production:
a Debug build shares the keychain, and iCloud Keychain, with TestFlight and App
Store builds, so staging needs its own link key and token items first, and a
registration that notices the Worker changed.
`BackendEnvironment.current` is this build's; nothing chooses at run time, and
there is no `ios/project.yml` setting. The `-scenes` list in a debug build names
the environment in its first section. The privacy and support links stay on
production's site in every build. The two environments, and how staging is set
up, are in "Environments" in
[`worker/README.md`](../../../worker/README.md#environments).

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

## App Check for the shield's button

The shield's extension can't link Firebase under its memory cap, so it can't mint an App Check token, and every Worker route needs one.
Isaac chose on December 22, 2026 (#553) to lend it the app's: the app saves each token it is handed (`AppCheckTokenShare`, a keychain item for this device only), and the button sends that one to `GET /log` until it expires.
Letting `/log` take a link key alone was turned down, because it loosens the Worker's check.

So the button can ask the Worker only for as long as the app's last token lasts, counted from when Shipped last ran.
That lifetime is the token time to live (TTL), set by hand in the Firebase console, under App Check, Apps, in the Shipped app's App Attest registration: one hour unless it is raised, and seven days at most.
How long a debug provider's token lasts was not checked.
Without a token that still has time left, the button asks nothing and decides on what the phone already has.
