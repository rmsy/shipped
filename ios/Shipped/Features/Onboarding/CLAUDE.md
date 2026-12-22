# Onboarding

**Onboarding (#108).**
`Features/Onboarding/Flow/` runs the 13 steps, saves progress on this device after each, and skips steps already satisfied.
Step tickets register their view in `OnboardingSteps.swift`.
Setup is finished (`.setupFinished`) when the paywall step completes, not before, so nothing locks earlier; Go ship stays until a tab is picked.
See `ios/Shipped/Features/Onboarding/README.md`.
