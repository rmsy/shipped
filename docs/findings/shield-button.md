# How the shield's button can open Shipped

Findings for [#80](https://github.com/rmsy/shipped/issues/80). The shield ticket
([#100](https://github.com/rmsy/shipped/issues/100)) builds on the route this file
recommends.

Status: the Duolingo route is written up below. The notification route, the
force-quit and notifications-off cases, the Xcode and TestFlight runs, and the
recommendation are still to do.

## What Duolingo does

Checked on December 16, 2026, from a 20-second screen recording on Isaac's iPhone.
Duolingo's Focus Mode was shielding X. The recording was studied as stills taken
every quarter second, and every fifteenth of a second around each button press. Its
sound was not used.

### The shield

- Duolingo's owl, a title ("Stay focused, _first name_!") and a line saying Duolingo
  blocked X to help you focus on learning.
- Two buttons: "Do a lesson" (primary) and "Focus Mode settings" (secondary).
- X also had iOS's own Face ID app lock on. Face ID ran first and the shield showed
  after it. That lock is an iOS setting, not part of Duolingo.

### Pressing a button

|                            | Do a lesson                                                                      | Focus Mode settings                                                                                                |
| -------------------------- | -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| Pressed at                 | about 8.0 s                                                                      | about 17.2 s                                                                                                       |
| Duolingo starts sliding in | 8.07 s                                                                           | 17.27 s                                                                                                            |
| Duolingo fully on screen   | about 8.5 s                                                                      | about 17.6 s                                                                                                       |
| Lands on                   | the launch screen, then the lesson path with the next lesson's Start button open | the lesson path with a "Need a break?" sheet: 15 minutes, 30 minutes, 1 hour, Unblock apps, Edit blocking settings |

- **Duolingo opens directly.** No notification banner appears at any point. The
  shield slides away with iOS's app-to-app transition, the same one as when one app
  opens another.
- **iOS treats X as the app that opened Duolingo.** Duolingo's status bar shows a
  "◀ X" back link in both cases.
- **Each button lands on its own screen.** The first press showed Duolingo's launch
  screen and the second didn't, so Duolingo was probably launched the first time and
  already running the second.
- **The shield stays.** Swiping back to X showed Face ID and then the same shield
  again.

### How it's done

Apple added a shield response that opens the app that set the shield:
[`ShieldActionResponse.openParentalControlsApp`](https://developer.apple.com/documentation/managedsettings/shieldactionresponse/openparentalcontrolsapp),
available from iOS 26.5. Apple's description: "An instruction for the system to open
your parental controls app that is responsible for shielding the application or web
browser." The recording matches it: a system-driven open within half a second, with
no notification and X as the source app.

The response carries no URL or screen. Duolingo landing on a different screen for
each button suggests its shield extension records which button was pressed
somewhere the app can read, such as the App Group, before returning the response,
and the app reads it when it opens. This is an inference from the recording.
Duolingo's code was not seen.

Other developers report the same route:

- [crashcards PR 22](https://github.com/AdvayMonga/crashcards/pull/22) returns the
  case on iOS 26.5 and posts a notification on older iOS. It notes that SDKs before
  26.5 don't name the case.
- [Counting reps with Vision and locking apps with Screen Time](https://dev.to/treamz/counting-reps-with-vision-and-locking-apps-with-screen-time-3m5p)
  returns `.openParentalControlsApp` on iOS 26.5 and later. It writes the pending
  action to the App Group first, so the app opens on the right screen. Older iOS gets
  a notification. With notifications off there, the app has no way back.
- Before 26.5, Apple's forums say opening the app from a shield isn't supported, and
  the known workaround is a local notification
  ([thread 793060](https://developer.apple.com/forums/thread/793060),
  [thread 820790](https://developer.apple.com/forums/thread/820790)).

### What the recording doesn't answer

- **Duolingo force-quit, and notifications off for Duolingo.** Not tried in the
  recording. The system opens the app itself, so neither should matter, but that
  needs a check on the phone.
- **The phone's iOS version.** The recording doesn't show it. The route above needs
  iOS 26.5 or later.

### What it means for Shipped

- On iOS 26.5 and later, `ShieldActionExtension` can return `.openParentalControlsApp`
  where the button should open Shipped. It's documented API, so it carries no App
  Review risk from private API.
- Shipped supports iOS 18.0 and later (`ios/project.yml`), so iOS 18.0 to 26.4 still
  needs another route, most likely the notification route in #80. That route needs
  alert-notification permission, which the app doesn't ask for today, and it can't
  reach a user who chose Never. The recommendation has to say what those users get.
- To open Shipped on the right screen, the extension writes what the user was doing,
  such as reconnecting GitHub, to the App Group before it returns. The app reads it
  when it becomes active.
- CI pins Xcode 26.3.0 (`XCODE_VERSION` in `.github/workflows/ci.yml`), whose SDK
  predates iOS 26.5 and doesn't have the case. Using it needs that pin moved to an
  Xcode with the iOS 26.5 SDK or later, in a change that owns CI.
