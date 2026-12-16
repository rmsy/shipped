# Widgets

Paths are from `ios/`.

The `Widgets` extension holds every widget, one folder per ticket
(`Extensions/Widgets/LockScreen/` is #126), each listed in
`WidgetsBundle.swift`. Widgets read the shared store only: no network, no
Firebase, no Sentry.

- **What they show** comes from `WidgetModel` in SharedKit
  (`Shared/Widgets/`): today's progress toward the goal, the streak, and
  whether it is a day off, setup isn't finished or the subscription ended.
  `WidgetInput.read(from:)` reads what it needs, and
  `WidgetModel.timeline(_:from:timeZone:)` gives the entries for now and for
  when today ends, so a widget moves to the next day on time by itself.
- **Reloading.** `WidgetRefresh.install(on: store)` reloads every widget
  after a write that changes what they show (today's progress, the goal, the
  kind of day, the lock's reason). It runs in the process that wrote, so
  every process that writes the store installs it once, right after opening
  the store.
- **Tapping** opens `WidgetLink.today`; the app handles it from #201.
  Timelines also refresh hourly, in case a writer didn't reload them.
- **Previews** of every size and state are in each widget's folder; step
  through the timeline in the canvas.
