# Lock

Paths are from `ios/`.

`Shared/Lock/` decides whether the picked apps are shielded, and puts the
shield up or takes it down. It runs in the app and in the
`DeviceActivityMonitor` extension.

- **One entry point.** Everything that can change the answer calls
  `LockEnforcer.run(_:)` (or `run(_:store:)` with a store already open) with a
  `Trigger`: app open, a push, background refresh, the shield's button, a
  settings change, a pass ending, the day ending. One run holds the store's lock once: it closes any days
  that ended without a close, decides, applies the shield and saves
  `DeviceMarkers.lastLock`. If it can't read its inputs, it takes the shield
  down and rethrows.
- **The decision** (`LockDecision.decide`) is pure, and checks in this order:
  not set up, Screen Time off or picks unreadable (unlocked); subscription
  ended after its grace period (unlocked); a day off; a pass still running
  (as the pass screen reads it, `PassRules.running`, so two uses in one
  week open the apps for the earlier one's hour);
  the goal met; otherwise locked, with the reason `reconnect` when every
  linked account the GitHub App is installed for needs reconnecting. It
  returns the reason and until when it holds. `SubscriptionLapse` says when a subscription ended.
- **Not set up** means onboarding hasn't finished on this device, no apps
  are picked, or no GitHub account is linked that the GitHub App is
  installed for (`installedAccounts`; one installed nowhere is
  `appNotInstalled`, with nothing to reconnect, so the app offers Connect
  GitHub instead). Onboarding finishes at the paywall, when
  `StoreSource.save(.setupFinished)` calls `LockEnforcer.finishSetup(store:)`. That time is kept in the device-only
  `LockState` (`device/lock-state.json`), because the app's own flag is in
  its `UserDefaults`, which extensions can't read.
- **Closing days** (`DayCloser`): each day that ended without a close gets
  one, with the kind it had (lapsed if the subscription had ended before the
  day did). It closes only days since this device was set up
  (`LockState.setUpSince`), at most 31 per run and 400 back, starts after a
  "start fresh", and skips a day written by a newer app.
- **Commits that arrive late** (#565, Isaac's ruling of December 22, 2026): a close is not final for commits the Worker received before the day ended.
  The day-end extension closes without the network, so a push that came late, or a phone that was offline, leaves a day closed without them.
  When a push or the log then delivers them, `Arrival` works the close out again (`DayProgress.countingLate`): its count rises, and a missed day is met if they reach its goal.
  It never lowers a count, and a commit received after the day's end never counts on it.
  Only the Worker's times are trusted for this (`Arrival.Contents.fromWorker`): the gap fill's can be a commit's own date, so what it adds never changes a close.
  So a day can change this way only while the Worker's 7-day log still holds its commits.
  A merge from iCloud never changes a close either: in a merge a met close wins over a missed one, and the device that closed without the commits works its close out when the Worker delivers them.
  A close doesn't record which commits it counted (#352), so a commit that reached the day another way first (iCloud, the gap fill) counts only as far as the delivery outweighs the close's whole count: it can count too little, never too much.
  A commit doesn't count once a setting that decides it (its repo's or owner's switch, a branch rule, co-authored) changed after the day closed, because nothing says whether it counted then.
  No run waits for the network before it closes: a launch closes ended days as before, and the catch-up that follows works them out.
  Leaving them open at launch would let a settings change that lands first close them by the new settings.
- **Moving the day end** (`DayRefiler`, #159): when the day end or the
  time zone isn't the one the last run used (kept in the device-only
  `device/day-filing.json`), the run first files the commits of today and
  the day before again, by both the old and the new day end (two days, or
  three when the change moves today itself). The closed day the moved
  boundary touches is worked out again by exactly the commits that crossed
  its end (`DayProgress.movingBounds`): its count, whether it was met and its
  "met" time change; its goal and kind don't. Days before it stay as they
  ended, and an open day counts by the new day end when it closes. The new
  day end and zone are noted in the same write, so each change is filed
  once; the first run on a device only notes them. Each close says which
  day end it is counted by (`DayClose.countedBy`: the day end, the zone and
  when the setting changed), so a close is worked out from the day end it
  names, never twice, and one counted by a newer setting than this device
  has is left alone. When today's or yesterday's close was counted by an
  older setting (a device that hadn't caught up closed it, and iCloud kept
  it), the run works it out the same way, or opens it again if it is today. A day that closed and
  is today again (a later day end, or a move west) loses its close and
  closes again when it ends by the new day end.
- **The shield** (`LockShield`, `ManagedSettingsShield`) shields the picked
  apps, categories, web domains and web categories in the store named
  `me.isaacmoore.shipped.shield`. Shipped itself is never shielded, and
  applying the same answer twice changes nothing.
- **The day-end schedule** (`DayEndSchedule`) is a repeating
  `DeviceActivity` activity, `shipped.dailyReset`, starting at the day end.
  `run` registers it again, outside the store's lock, when the day end or
  time zone changed, and on app open or day end if the system has lost it.
  The extension runs `.dayEnd` when it starts, and `.passEnd` for any other
  activity.

Tests are in `SharedKitTests/Lock/`, with a fake shield and scheduler. Real
shielding works only on a device.
