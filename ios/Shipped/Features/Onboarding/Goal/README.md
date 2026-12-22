# Onboarding steps 5 to 8: GitHub, the goal, the promise and the days

Paths are from `ios/`. Built in #110, from the boards Onboard05 to Onboard08.

`Shipped/Features/Onboarding/Goal/` holds four steps, registered in
`Flow/OnboardingSteps.swift`:

- **Connect GitHub** (`ConnectGitHubStep`): one button runs the shared
  connect step (`AppModel.gitHubAccounts`). Connected, or linked already, the
  step finishes and the last 28 days start loading. Cancelled, it stays as it
  was. Installed nowhere, or failed, it says why (`ConnectFailureText`) in
  place of the line under the dots, and the button tries again. The flow skips
  this step once an account is linked, going back too.
- **Daily goal** (`DailyGoalStep`): drag the number, or tap a neighbour, from
  1 to 100 (`CommitGoal.range`), 5 to start. Behind it are the last 28 days
  and how many would have met the goal; dragging the chart's line sets the
  goal too, except at accessibility text sizes, where the page scrolls.
- **The promise** (`PromiseStep`): the goal in words, signed with a finger or
  with typed initials; "I promise" waits for either. The pad's own action
  signs for VoiceOver, Switch Control and a keyboard. At accessibility text
  sizes the page scrolls, so only a finger moving sideways writes. The
  signature lives in the view's state only: nothing saves, sends or logs it. Once promised, the
  page turns orange for 0.9 seconds, then the step finishes.
- **Which days count** (`CountingDaysStep`): Monday to Friday to start. Tap a
  day or swipe across several; the last day on can't be turned off. At
  accessibility text sizes the buttons sit four to a row, the dots go, and
  there is no swiping.

Steps 6 and 8 save on Continue, through `AppModel.changeSettings`, stamped as
the user's own choice even when nothing was moved, so it wins over another
device's default. If the save fails, the step stays.

## The last 28 days

`GoalHistory` reads `Backfill.baseline()` (#103) and keeps the days in memory
while onboarding runs; they are never stored. The goal step keeps the chart's
space while they are read, so the number doesn't move under a finger. When
GitHub can't say in time, or there were no commits, the number stands alone.

## Parts

- `GoalRules.swift`: what the steps decide, pure: the start value, the levels,
  the dial's and the chart's arithmetic, the days' rules and the swipe.
- `GoalNumber.swift`: the large numbers, drawn from the outline of the design
  system's `display` style, since they are larger than any type style.
- `Signature.swift`: the ink.
- `SidewaysPan.swift`: a finger moving sideways, for the dial, the days and,
  at accessibility text sizes, the pad. A finger moving up or down on them
  scrolls the page, which a SwiftUI `DragGesture` would stop.

Tests are in `ShippedTests/Onboarding/GoalStepTests.swift`.

## On fixture data

GitHub is faked and connects at once, and the 28 days are a sample.
`-scene onboardingGoalSteps` runs the four steps outside the flow, then lists
what they saved; its GitHub is cancelled, then installed nowhere, then offline,
before it connects. `ShippedUITests/Onboarding/GoalTests.swift` drives it. Each
step also opens alone: `onboardingConnectGitHub`, `onboardingConnectFailed`,
`onboardingDailyGoal`, `onboardingDailyGoalNoHistory`, `onboardingPromise`,
`onboardingPromiseSigned` and `onboardingDays`.
