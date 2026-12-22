# Onboarding steps 5 to 8: GitHub, the goal, the promise and the days

Decisions and traps; the code says the rest.

- **The signature is never saved, sent or logged.**
  It lives in the promise step's view and goes with it.
- **The goal and the days are always stamped as the user's own choice**, even when nothing was moved, so they win over another device's default.
  `AppModel.setSetting` skips an unchanged value, so these steps save with `changeSettings`.
- **The goal starts at 5 on screen, not at `CommitGoal.initial`** (1), until the user has set one.
- **The last 28 days are never stored.**
  `GoalHistory` keeps them in memory while onboarding runs, and 28 days with no commits count as no history.
- **Use `SidewaysPan`, not a `DragGesture`, for a finger moving sideways on a page that scrolls.**
  A `DragGesture`, even a simultaneous one, stops the page scrolling whichever way the finger goes.
  The days keep a `DragGesture`: `SidewaysPan` didn't get a swipe that starts on a button, and their row is there only at sizes where the page rarely scrolls.
- **The words under a large number come from a plural that holds the number**, which is taken out afterwards (`GoalWords`).
  Xcode refuses a plural without its number.
- **A shape with no height draws nothing**, so the goal's dashed line has a height of 2.
