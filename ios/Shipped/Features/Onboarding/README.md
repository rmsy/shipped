# Onboarding

Paths are from `ios/`.

## The flow and its steps

`Shipped/Features/Onboarding/Flow/` runs the 13 steps (#108).
`OnboardingStep` lists them in order; `OnboardingSteps.swift` maps each to
its view, and a step ticket replaces its placeholder line there. A step's view:

- calls `onboarding.finish()` (`@Environment(\.onboarding)`) when it is done:
  the flow saves that on this device and moves on, skipping steps whose
  result is already there (a linked account, Screen Time allowed);
- reads `@Environment(\.onboardingSurface)` for its text and button colours
  (`.brand` or `.canvas`, from the prototype's palette for the step), and can
  change it while it shows with `.onboardingSurface(_:)`;
- can take over Back while it shows with `.onboardingBack(isActive:)`, as
  the practice's day two and the trial reminder do.

The flow draws Back, the progress and the background; steps draw the rest,
dot field included. Back shows on every step but the first and Go ship.
The status bar is dark on the orange, in dark mode too: SwiftUI sets it only
through the window's appearance, so on an orange step the window is asked
for light and the flow puts the system's own appearance back for its views
(`OnboardingStatusBar.swift`). What UIKit draws from the window's appearance
instead (alerts, system sheets, the keyboard) can come up light on those
steps; #296 sets the status bar without that.
Finishing the paywall saves `.setupFinished`, so the lock can start and the
next open goes to Today; the flow stays on Go ship until a tab is picked.
On fixture data the progress is kept apart and starts over on each launch,
unless the launch arguments include `-keepOnboarding`.

The funnel's `activated` event is logged once per install, the first time a
commit counts after the paywall finished on this device, whatever is on
screen: Go ship and `AppModel` both pass today's count to
`GoShip/GoShipActivation.swift`, which keeps the one flag. A device set up
through the second-device flow never logs it, and nothing is logged on
fixture data.

## The practice ship (steps 1 to 4)

`Shipped/Features/Onboarding/Practice/` (#109) is the pretend run before
anything is connected. Step 1 picks what distracts you (one of four); step 2
locks it, and three taps of "Ship a test commit" fill the lock's dots and
count to 3 of 3; step 3 opens it, with the goal-met haptic; step 4 is a
pretend day two at 2 of 3 that ends, on the last commit, on a 2-day streak.
Back from the streak returns to day two's lock.

Nothing in it is real: `PracticeModel` keeps the pick and day two's state in
memory only (a relaunch starts the practice over), and the steps read and
write nothing in the store, log no analytics of their own (the flow's funnel
events still run) and touch neither the network nor Screen Time. Steps 2 to 4
carry "Practice" above the headline, read with it by VoiceOver as one
heading. In debug builds each practice page opens alone with
`-scene practiceLocked`, `practiceUnlocked`, `practiceDayTwo` or
`practiceStreak` (without the flow's header).

## The steps

- Steps 9 to 11, Screen Time, Choose apps and Notifications (#111):
  [Setup/README.md](Setup/README.md).
