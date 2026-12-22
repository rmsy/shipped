# Notifications

Paths are from `ios/`.

Notifications in Settings (#120) picks the style (Every commit, Only big
moments, Never, synced through iCloud) and turns "Notify on this iPhone" (or
iPad, kept on this device) on or off. Each change saves at once; there is no
Done.

## The service

`Shipped/Services/Notifications.swift` is the one place that knows whether
iOS lets Shipped notify. Screens make a `NotificationService` from the model
and call it; it never keeps anything between calls.

- **`choose(_:)`** saves a style. A style that notifies shows Apple's prompt
  first if iOS hasn't asked yet and this device's switch is on. Whatever the
  answer, the style saves: it is synced, so the user's other devices keep
  notifying, and only this device goes quiet. With the switch off it saves
  without asking: that device doesn't notify, and the prompt comes when the
  switch is turned on.
- **`setNotifyOnThisDevice(_:)`** turns the switch on or off. On, with a
  style that notifies and iOS not asked yet, it shows the prompt first; the
  switch saves as set whatever the answer.
- **iOS turning notifications off** changes nothing saved (Isaac's ruling on
  #120's pull request). The push mode the Worker gets for this device is
  `never` while they're off, so only this device goes quiet, and the page
  says so. `permission()` reads what iOS allows.
- **`askForTrialReminder()`** is for the trial reminder (#52): it asks iOS
  if it hasn't asked yet and never changes the style, so a user on Never
  stays on Never and gets only that reminder. `PaywallModel.allowReminder`
  calls it for the reminder's step (12c), on the paywall and on
  "Subscription ended" (#429); `TrialReminder` itself only reads the
  permission, for the subscription service.
- **Onboarding's step 11** turns this device's switch on, then calls
  `choose(_:)` (`chooseInOnboarding(_:)`, #313), so a decline there keeps
  the picked style too. Nothing else in the app asks iOS for notification
  permission.
- **The Worker** hears this device's push mode after each change, from
  `Ingest.reportState`, which sends only when the state changed: a style
  saved goes through the store, which reports every settings save; the
  switch and the trial reminder's ask report here; and on foreground the
  catch-up reports anyway. The mode is the style when the switch is on and
  iOS allows notifications, and `never` (silent pushes) otherwise
  (`DeviceStateReport`, tested in `SharedKitTests/Ingest/PushModeTests.swift`).

## The page

- The Style row opens a menu of the three styles, and the switch follows it,
  whatever iOS allows.
- While notifications are off in iOS and this device would otherwise notify
  (a style other than Never, and the switch on), a quiet note under them says
  this iPhone (or iPad) won't get notifications until they're turned on in
  iOS Settings, with a button to Shipped's notification settings there
  (`NotificationRules.flagsOffInIOS`, `openNotificationSettingsURLString`).
  The page reads iOS again on returning from there.
- The board's "Your other devices" list is not built: no device knows the
  others' switches, which stay on each device and aren't in the contract.

## Fakes

On fixture data `AppModel.notificationSystem` is a `FakeNotificationSystem`
that never asks iOS. It starts from a permission, asks once like iOS, and
draws a demo prompt (`.notificationPrompts(_:)`).
It starts from allowed, or from what the launch argument `-notifications allowed|notAsked|denied` says; onboarding's step 11 always starts from not asked.
The scenes start it from
each permission: `notifications` (allowed), `notificationsNotAsked` and
`notificationsOff`, through the `notificationSystem` environment value.

Tests: `ShippedTests/Notifications/` (the service's rules, with a scripted
system), `ShippedUITests/Notifications/` (each style, the prompt, the note
while iOS has them off, the switch).
