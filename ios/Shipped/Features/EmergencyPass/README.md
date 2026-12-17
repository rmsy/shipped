# Emergency pass screen

Paths are from `ios/`.

`Shipped/Features/EmergencyPass/` is the screen that uses the pass (#101).
It opens from Settings only, through `Route.emergencyPass`; the shield never
offers it. The rules are in [Shared/Pass/](../../../Shared/Pass/README.md).

- **Three states**, from the Pass and PassUsed boards: available (press and
  hold the ring for 1.6 seconds while it fills; letting go early empties
  it), running (the time left and when apps lock again; the boards don't
  draw it in the app, so it follows the Pass board's running ring), and
  used (when it was used and the weekday the next one comes).
- **Using it** (`EmergencyPassScreen.usePass`) reads the store and the
  clock afresh, since the screen may have stood open or another device may
  have used the pass, then saves the use through `AppModel.save(.passUse)`,
  which writes it to the synced store and decides the lock. On the real
  store (`AppModel.isLive`), `PassActivityController` then registers the
  pass's end with Screen Time and starts the Live Activity; under a
  fixture neither happens. The haptic is `Haptic.passStarted`.
- **The countdown** moves every second while the pass runs, between the
  model's quarter-hour ticks: only the ring redraws, counting on from
  `model.now` by the real time since it was read, so under a fixture it
  starts at the fixture's time. At the pass's end it calls
  `AppModel.refresh()`, which decides the lock again in case Screen Time's
  callback is late, and shows the used state.
- **VoiceOver, Switch Control and Voice Control** can't press and hold:
  activating the ring asks to confirm ("Use your pass now?") instead.
- **The Live Activity** is drawn by `Extensions/Widgets/PassLiveActivity.swift`
  on the Lock Screen and in the Dynamic Island. It goes stale at the pass's
  end and says so. This screen ends finished ones when it appears; ending
  them from the app's foreground path and at the pass's end is #281.
- **The title** is the navigation bar's, inline, so Settings' back button
  and swipe stay.

Fixtures: `threeOfFive` (available), `passRunning`, `passUsed`. UI tests are
in `ShippedUITests/EmergencyPass/`.
