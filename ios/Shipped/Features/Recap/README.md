# Recap

Paths are from `ios/`.

## When it plays

The recap (#113) plays by itself once a day, after the goal is met.
`.playsRecap()` on the tabs (`Shipped/App/RootView.swift`) shows
`Route.recap` when `RecapRules.shouldPlay` says so, and opening it marks
today's recap seen with `StoreChange.recapSeen`. The seen time is kept in
the day record, which syncs, so another device doesn't play it again;
`StoreSource` keeps the earliest time.

- Today replays it with `router.show(.recap)`.
- The goal-met notification shows it when
  `model.recapPlays(.notification(day))` says so.

## After it closes

Closing the recap (or the pages after the goal) is when Shipped may ask
for an App Store rating, with Apple's prompt and nothing before it
(#68). `ReviewPrompt` in `Shipped/Services/ReviewPrompt.swift` decides:
from the third met day on, never on the day the device was set up or a
pass day, at most once every 14 days across devices (the last ask is
`SyncedMarkers.lastReviewPromptAt`) and once per app version. It never
asks on a fixture.

## What it shows

`RecapContent.make` is pure and builds everything the pages draw: the
commits that count today (the same list the goal is decided from), then
the pages after the goal (streak, finish, week, next milestone), each only
when it has something to say. Weeks start on the locale's first weekday,
which the caller passes. `Route.afterTheGoal` shows those pages without
the commits.

## How it looks

Each page has its own look (`PageLook`: orange, dark or light), the same
in light and dark mode, and sets the status bar to read on it with
`.statusBar(on:)`.
