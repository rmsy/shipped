# What counts

- **An org's switch takes its repos with it** (#119).
  Their own switches go, so they follow the org again, as the approved board behaves; the user can then turn any of them back.

- **When a change asks first.**
  `CountsDrop` compares the lock's own decision before and after the change (`SettingsLockCheck.outcome`).
  So nothing asks during an emergency pass or on a day off, when apps are open whatever the count is.

- **Closing a page waits for its sheet.**
  A page closed, or a page pushed, while a sheet over it is still closing can be dropped by SwiftUI.
  `CountsEditor.sheetClosed` and `CountsBranchesPage` act only once the sheet is gone.

- **Reauthorizing can link another account.**
  When the App is installed nowhere, only the whole connect step installs it, and that links whoever signs in.
  `RepoListUpdate` checks which account came back.
