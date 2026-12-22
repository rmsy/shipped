# Widgets

Paths are from `ios/`.

The `Widgets` extension holds every widget, one folder per ticket
(`Extensions/Widgets/LockScreen/` is #126, `Extensions/Widgets/HomeScreen/`
#127), each listed in `WidgetsBundle.swift`. Widgets read the shared store
only: no network, no Firebase, no Sentry.

- **Shared by every widget** (`Extensions/Widgets/Shared/`): `WidgetCopy`
  and `Widgets.xcstrings` hold what the Lock Screen and Home Screen widgets
  say alike ("Goal met", "Day off", what they say when setup isn't finished,
  the subscription ended or the store can't be read, and VoiceOver's
  sentence for today's progress), so each string is approved and
  translated once. Each family's own copy type and catalog keep only the
  strings it alone shows. `WidgetTimeline` is the one timeline rule: the
  entries for now and for each later change known in advance (below), a
  fresh timeline within the hour, and, when the store can't be read, one
  entry with no model and another try in 15 minutes. A new widget builds its
  timeline with it.

- **What they show** comes from `WidgetModel` in SharedKit
  (`Shared/Widgets/`): today's progress toward the goal, the streak, the
  latest counted commits, and whether it is a day off, setup isn't finished
  or the subscription ended. `WidgetWeek` adds the week holding today for
  This week, starting on the locale's first weekday as History does.
  Days before the user started fresh are left out, as in the app.
  `WidgetInput.read(from:)` reads what they need, and
  `WidgetModel.timeline(_:from:timeZone:)` gives the entries for now, for
  when today ends and for when a running emergency pass ends, so a widget
  moves on by itself, on time.
- **While the apps are already open** for a reason other than the goal, such
  as a running pass, Today's commits doesn't say they will unlock
  (`WidgetModel.appsAlreadyOpen`, from the last lock decision by
  `LockOutcome.appsAlreadyOpen(at:)`).
- **The Home Screen widgets** are small Today, Today's commits (medium),
  Streak (small) and This week (medium). Today's commits hides the commits'
  messages until the user turns them on in the widget's settings, and shows
  when each counted instead. Each widget keeps the board's colours whatever
  the phone's appearance; in StandBy and the tinted and clear Home Screen
  styles they turn plain, with the number taking the tint. Their text stops
  growing at the xxxLarge size, since a widget's size is fixed; VoiceOver
  reads each as one or two sentences.
- **Reloading.** `WidgetRefresh` reloads every widget after a write that
  changes what they show (today's progress, the goal, the kind of day, the
  lock's reason, the day the user started fresh from). It runs in the
  process that wrote, and `SharedStore.open()` installs it, so every process
  that writes the store has it without a call of its own.
- **Tapping** opens `WidgetLink.today`, or `WidgetLink.history` from This
  week, and the app shows that tab (see "Links" in
  [Shipped/App/README.md](../../Shipped/App/README.md)). Timelines also
  refresh hourly (`WidgetTimeline`).
- **The emergency pass's Live Activity** (`PassLiveActivity.swift`, #101)
  draws the pass on the Lock Screen and in the Dynamic Island from
  `PassActivityAttributes` (see [Shared/Pass](../../Shared/Pass/README.md)).
  The app starts it; it needs no updates and reads nothing from the store.
- **Previews** of every size and state are in each widget's folder; step
  through the timeline in the canvas.
- **Text sizes on the Lock Screen.** A Lock Screen widget's size is fixed
  as well, so the circle's mark and "Day off" stop growing at xxxLarge, and
  the rectangle's text at accessibility1, where it has already dropped its
  "Shipped" line. The ring's count stops at 24 points (`ringNumber`).
