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
