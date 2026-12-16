# The dot field against the prototype, and its frame rate

Findings for [#166](https://github.com/rmsy/shipped/issues/166), which checks the
dot field that [#107](https://github.com/rmsy/shipped/issues/107) built
([PR #163](https://github.com/rmsy/shipped/pull/163)) against the
[onboarding prototype](https://claude.ai/artifact/HmWMkkUrLBCncWk8Thy19D) (version
1797366030-0a0b). Checked on December 16, 2026, from `main` at 867889e.

In short: the dots match the prototype, with one visible difference, the digits'
font, which is for Isaac to rule on. On a simulator the field holds 60 fps with one
Canvas pass a frame, except for about a third of a second in a few moves. A Debug
build also drops a frame or two the first time each shape appears, and hung once,
for 330 ms, while the app was idle; an optimised build did neither. That needs
a phone to judge: [#234](https://github.com/rmsy/shipped/issues/234).

## How it was checked

- **The app**: a Debug build of `DotFieldGallery` (`-scene dotField`) on an iPhone 17
  simulator (iOS 26.4, slimmed with simslim), recorded with
  `xcrun simctl io recordVideo` while Play all ran through all 17 shapes, lighting
  the flame on the way. Once as it is and once with Reduce Motion on.
- **The prototype**: its `index.html`, run in Chromium at 390 × 844 points and
  recorded while a script took it through the same steps in the same order, 1.6
  seconds apart, as Play all does. Again once as it is and once with Reduce Motion.
- The two recordings were put side by side, and a still of each shape was taken once
  it had settled. The recordings and stills went to Isaac in the project thread.
  They are not in this repository, which is public and holds no design boards.

## Each difference #163 lists

| #163's difference         | What the recordings show                                                                                                                                                                                                                                                                                              |
| ------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1. How the mask is filled | No difference to see. Every silhouette has the same outline, depth shading and dot sizes as the prototype's.                                                                                                                                                                                                          |
| 2. Digits                 | **Different.** The app's digits are about 12% wider and heavier than the prototype's. See below.                                                                                                                                                                                                                      |
| 3. Where each shape sits  | Each shape sits at the centre of the field, as #163 says. The gallery pads its field by `Spacing.screen` (24 points), so its shapes are drawn at 0.91 of the prototype's size on an iPhone 17 and 0.84 on an iPhone SE. A screen that wants the prototype's size gives the field the screen's full width (see below). |
| 4. Phase of the breathing | Nothing to see.                                                                                                                                                                                                                                                                                                       |
| 5. Opacity in 32 steps    | No banding to see, including the lock filling up and the flame's fire ramp.                                                                                                                                                                                                                                           |
| 6. Reduce Motion          | As #163 says: the old shape fades out as the new one fades in, where the prototype jumps. Nothing breathes or tilts, and the flame lights at its final colours with its glow, no gold flash.                                                                                                                          |
| 7. Haptics                | A simulator plays no haptics, so there is nothing to record. In the code only the soft tap when a finger lands on the dots is in the field, as #163 says. The prototype's "Rigid · lock" and "Success · open" belong to the screens.                                                                                  |

### The digits

The prototype draws a number with the canvas font
`900 … -apple-system, "Helvetica Neue", sans-serif`. Chromium doesn't know
`-apple-system`, so it falls back to Helvetica Neue, whose heaviest weight is Bold.
Measured in Chromium, a 340-pixel "2" is 175 × 243 pixels in that font list and in
Helvetica Neue, but 189 × 244 in `system-ui` and 194 × 244 in SF Pro Display.

The approved frame of the 2-day streak (`frames/04-day-two.jpg` in the prototype)
has a "2" of 176 × 246 reference points: Helvetica Neue. The app draws the system
font at weight Black, SF Pro, as Safari on an iPhone would: its "2" is about
198 × 247. The two are the same height, but the app's is wider and heavier, with a
flatter top.

Which is right is a design question, so it is left for Isaac. Matching the approved
frames would mean drawing digits in Helvetica Neue Bold (a change in `DotLayouts`).
Keeping SF Pro Black matches what the prototype shows in Safari.

### The shape's size on a screen

The field scales the prototype's 390-point phone to its own width. On an iPhone 17
(402 points) a field as wide as the screen draws each shape at 1.03 of the
prototype's size. Inside the usual 24-point margins it is 0.91, and 0.84 on an
iPhone SE. The onboarding screens decide this
([#108](https://github.com/rmsy/shipped/issues/108)). To match the prototype they
place the field across the full width, not inside the margins. The field also
shrinks a shape that it is too short for: it needs the shape's reference height
times that scale, which for most shapes is 300 reference points, so about 309 points
of height on an iPhone 17.

## Frame rate

### What was measured, and on what

- **No phone was used.** Instruments' frame tools don't run on a simulator: Animation
  Hitches stops with "The Hitches instrument is not supported on iOS Simulator", and
  Core Animation FPS and Frame Lifetimes with "The graphics instruments do not support
  the current device" (Xcode 27.3). So this is not
  the measurement the ticket asks for: [#234](https://github.com/rmsy/shipped/issues/234)
  measures it on an iPhone.
- **No iOS 18 simulator either.** This Mac has iOS 26.0 to 26.4 installed and no
  iOS 18 runtime. iOS 26 doesn't run on the iPhone XS, so the simulator was the
  oldest model it does run on, an **iPhone SE (2nd generation) on iOS 26.0**.
- A simulator draws with the Mac's GPU, so its times say how much work the app does
  each frame, not how long an A12 or A13 takes to show it.
- Each frame was timed with a signpost around the Canvas closure, added for the
  measurement only and not committed, while Time Profiler recorded 50 seconds of
  Play all. That run was done twice: with a Debug build, and with a Debug build
  compiled with `-O`, which is how a Release build runs the field's code.
  (The gallery is in Debug builds only.)

### Results

|                                 | Debug            | Debug with `-O`  |
| ------------------------------- | ---------------- | ---------------- |
| Frames in 50.6 s                | 2,978 (58.9 fps) | 2,978 (58.9 fps) |
| Canvas passes per frame         | 1                | 1                |
| Canvas closure, median          | 1.6 ms           | 0.5 ms           |
| Canvas closure, 99th percentile | 3.0 ms           | 1.3 ms           |
| Canvas closure, longest         | 5.1 ms           | 2.3 ms           |
| Frames later than 25 ms         | 33 of 2,977      | 52 of 2,977      |
| Hangs                           | one of 330 ms    | none             |

- **Steady state is 60 fps.** The median interval between frames is 16.67 ms in
  both builds, and the app's work for a frame is well under its 16.7 ms.
- **In Debug, a shape's first appearance drops a frame or two.** Its layout is
  worked out on the main thread the first time it is shown: 30 to 50 ms of
  `DotLayouts.rasterize`, `distanceField` and `sample`. With `-O` it was too small to
  show up. That work runs on the Mac's CPU here, which is faster than an A12 or A13,
  so #234 times first appearances on a phone too.
- **In Debug, one hang of 330 ms**, about 0.3 seconds into the move to the
  chat bubble. The main thread was idle during it (8 samples in 330 ms), so it was
  not the field's work. It didn't recur.
- **A few moves run at 30 fps for about a third of a second.** With `-O`, judging by when they fell in the 1.6-second steps: into the
  practice check, out of it to the day-two lock, out of the streak number to
  Connect GitHub's symbol, and out of the "Goal met" check. In Debug only the move
  out of the practice check did. In each, about ten frames in a row took 33 ms,
  while the main thread worked about 3 ms a frame. So the time went to drawing
  outside the app (the render server and the GPU), which the simulator can't show
  for a phone. #234 checks them with
  Animation Hitches on an iPhone.

## What was changed

Nothing in `ios/Shipped/DesignSystem/DotField/`: no difference was a defect to fix
without Isaac's call, and the frame drops need a phone to diagnose.
