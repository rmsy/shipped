# Settings

Paths are from `ios/`.

Settings (#118) lists the goal, the days that count, the day end and the
locked apps, which open Settings' own pages (`Route.settingsPage`), then
GitHub accounts, What counts, Notifications, Emergency pass, Subscription
and Help and feedback, which open their own features' screens through
their routes. Each row shows a short current value (`SettingsSummary`,
worded by `SettingsText`). The screen reads `AppModel`, so a setting
changed on another device shows at once.

- **Saving.** Each page edits a copy and saves it with Done
  (`SettingsDoneButton`), which closes the page, or keeps it open with a
  line saying it couldn't save; going back leaves the setting as it was.
  A page saves one setting with `model.setSetting(\.goal, to:)`, which
  goes through `model.changeSettings`; that stamps each change with the source's clock
  so the latest change wins across devices, and the picks with
  `model.changeDevice` (`SettingsEdit.swift`). The store merges a settings
  save into what it holds by each setting's latest change (`Merge.settings`),
  so a change made elsewhere since the model read them (another device
  through iCloud, a push) stays. The picks carry no change time: if the
  device setup changed since the model read it, the store refuses the stale
  copy, and the model reads it again and applies the change once more on
  top.
  The store runs the lock decision on every save (`LockEnforcer.run` with
  `.settingsChanged`), so a change takes effect at once, today included,
  and a new day end registers the day-end schedule again.
- **The warning.** Before saving, a page asks `SettingsLockCheck` whether
  the change locks apps that are open now (the goal raised past today's
  count, today turned back on, a day end that moves "now" into a day whose
  goal isn't met, new picks on a phone whose old ones couldn't be read).
  It runs the lock's own `LockDecision` on the state before and after
  (`model.settingLocksAgain(\.goal, to:)`), and Done gets a line saying so.
  It builds the lock's input itself, from the model, so it can differ from
  what the store's run decides in rare cases (picks that read back empty).
- **Daily goal** puts a minus and a plus either side of the number. At
  accessibility text sizes they move below it, so "5 commits a day" has
  the full width and breaks only between words (#400).
- **Days** keep at least one day on: the last one's button is disabled.
  The week follows the locale's first weekday, and so do the row's
  "Mon to Fri" and lists.
- **Day ends** offers every half hour, and the saved time if it falls
  between them. VoiceOver adjusts it with a swipe. The times either side
  are secondary text, not faded, so they pass the contrast audit.
- **Locked apps** is Apple's `FamilyActivityPicker` with this device's
  picks. While nothing is picked, "Pick at least one app." stands in for
  Done (a dimmed button fails the contrast audit), since no picks would
  lock nothing. The audit finds elements with no description inside
  Apple's picker, which the app can't label, so they are exempt (#295).
  The audit reports them with no element at all; every element of the
  page's own has a label or an identifier.
- **What counts** shows how many of the synced repo list's repos count
  ("12 of 14 repos"), by counting's own rule (`Filters.includes`), so a
  repo switched back on inside an org that is off counts. It shows no value
  while the list is empty, before any device has read it from GitHub.
  **Subscription** reads the same `SubscriptionStanding` as the
  Subscription page (#345), so the two always agree. A trial reads "Free
  trial" whatever the plan, so the charge after it is no surprise (Isaac,
  December 22). While paid up it shows the plan ("Yearly", "Monthly", from
  `AppModel.plan`), or "Active" while the plan isn't known. Lifetime access reads "Lifetime", plan known or not. A
  failed renewal reads "Payment problem" through Apple's grace period and
  "Ended" after it or in billing retry (the lock's `SubscriptionLapse`,
  #124), whatever the plan, and never subscribed reads "Ended" too. It
  shows no value before the App Store has answered.
- **The iCloud note** follows iCloud sync's status (`AppModel.iCloudStatus`,
  from `CloudSyncStatusModel`), mapped by `ICloudNote(_:)`: signed out or
  restricted reads "off" and full reads "full", each with a button to iOS
  Settings. After the user deleted Shipped's data from iCloud it reads
  "paused", with a button that syncs again
  (`CloudSync.resumeAfterICloudDeletion`). Anything else shows nothing: a
  different iCloud account is the second-device flow's to ask about (#106).
  Sync never runs on a fixture, so the scenes `settingsICloudOff`,
  `settingsICloudFull` and `settingsICloudPaused` give the model a status
  that stands still with `.iCloudStatus(_:)` (debug builds only); "Sync
  again" there turns it on.

Tests: `ShippedTests/Settings/` (row values, the lock check, the iCloud
note and the goal's layout at the largest text size), `ShippedUITests/Settings/` (each page, the warning, the last day, the
iCloud notes).
