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
  first if iOS hasn't asked yet and this device's switch is on; declining it
  saves Never. With the switch off it saves without asking: that device
  doesn't notify, and the prompt comes when the switch is turned on.
- **`setNotifyOnThisDevice(_:)`** turns the switch on or off. On, with a
  style that notifies and iOS not asked yet, it shows the prompt first;
  declining leaves the switch off and the style as it was, so the user's
  other devices keep notifying.
- **`follow()`** reads what iOS allows. If notifications were turned off in
  iOS on a device whose switch is on, the style quietly becomes Never, with
  no message. It does so once, when it first sees them off (the last
  permission seen is kept on this device), so a style picked later on
  another device stays. Turning them back on in iOS leaves Never as it is.
  A device whose switch is off leaves the synced style alone. The root view
  runs it
  on every open and return to the foreground
  (`.followsNotificationPermission()`), and the page runs it when it shows.
- **`askForTrialReminder()`** is for the trial reminder (#52): it asks iOS
  if it hasn't asked yet and never changes the style, so a user on Never
  stays on Never and gets only that reminder.
- **The Worker** hears this device's push mode after each change, from
  `Ingest.reportState`, which sends only when the state changed: a style
  saved goes through the store, which reports every settings save; the
  switch and the trial reminder's ask report here; and on foreground the
  catch-up reports anyway. The mode is the style when the switch is on and
  iOS allows notifications, and `never` (silent pushes) otherwise
  (`DeviceStateReport`, tested in `SharedKitTests/Ingest/PushModeTests.swift`).

## The page

- While iOS allows notifications or hasn't asked yet: the Style row opens a
  menu of the three styles, and the switch follows it.
- While notifications are off in iOS: the Style row reads its value (Never,
  unless this device's switch is off), with the quiet note and a button to
  Shipped's notification settings in iOS (`openNotificationSettingsURLString`).
  The page reads iOS again on returning from there.
- The board's "Your other devices" list is not built: no device knows the
  others' switches, which stay on each device and aren't in the contract.

## Fakes

On fixture data `AppModel.notificationSystem` is a `FakeNotificationSystem`
that never asks iOS. It starts from a permission, asks once like iOS, and
draws a demo prompt (`.notificationPrompts(_:)`). The scenes start it from
each permission: `notifications` (allowed), `notificationsNotAsked` and
`notificationsOff`, through the `notificationSystem` environment value.

Tests: `ShippedTests/Notifications/` (the service's rules, with a scripted
system), `ShippedUITests/Notifications/` (each style, the prompt, iOS off,
the switch).
