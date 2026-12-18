# Emergency pass

Paths are from `ios/`.

`Shared/Pass/` holds the emergency pass's rules and what the app and its
extensions share about it (#101). The screen is in
[Shipped/Features/EmergencyPass/](../../Shipped/Features/EmergencyPass/README.md).

- **The rules** (`PassRules`) are pure: the clock, the day end and the time
  zone are passed in. One pass a week; the week is named by its Monday and
  starts on Monday at the day end, so a pass used at 3:30 AM on Monday (the
  day ending at 4:00) is the week before's. A pass lasts
  `PassRules.duration`, one hour, from the moment it is used.
  `availability` says whether it is available, running (`.running(use)`)
  or used (`.used(use, nextAt:)`); `running(uses:at:)` says only which use
  is running, with no week arithmetic; `use(at:…)` makes the use, or `nil`
  if the pass isn't available.
- **Two devices.** A use is a `PassUse` in the synced store
  (`StoreKey.passUses`). Two uses in the same week (two devices offline)
  are one: the one that started first, whole (`PassRules.merged`), so the
  user gets one hour, not two. A tie goes to the one that ends first, then
  by device, then the larger by stored JSON (two that differ only in fields
  a newer version wrote), so the pick is the same in any order. iCloud sync
  (`Merge.passUses`) is this rule alone, and the lock decision reads uses
  by it too.
  Uses in different weeks are kept, even if they overlap either side of
  Monday's reset; then the one ending last is running, as the lock
  decision reads it.
- **The lock.** A pass never touches a day's record: the day still needs
  its goal met, and the streak is not protected. `LockDecision` reads the
  running pass through `PassRules.running`, as the pass screen does
  (see [Lock](../Lock/README.md)).
- **Ending it** (`PassSchedule`): using the pass registers a one-off
  Screen Time activity, `shipped.pass`, from its start to its end rounded up
  to the minute. The `DeviceActivityMonitor` extension runs
  `LockEnforcer.run(.passEnd)` for any activity that isn't the day end's. If
  that callback is missed, the next entry point locks, because the end has
  passed. Only the device that used the pass registers it; another device
  locks again at its next entry point (#281).
- **The Live Activity**'s attributes (`PassActivityAttributes`) are here so
  the app can start it and the `Widgets` extension can draw it. Its state
  is the start and end, which is all it needs: the countdown and bar are
  timers the system draws, and it goes stale at the end. Ending it once
  the pass is over, wherever the app is, is #281.

Tests are in `SharedKitTests/Pass/`, with a fake scheduler. Real shielding
and the Screen Time callback work only on a device (#134).
