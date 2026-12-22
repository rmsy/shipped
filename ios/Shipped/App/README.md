# App shell

Paths are from `ios/`.

`Shipped/App/` holds the app's frame (#88). Screen tickets fill in their own
folder under `Shipped/Features/` and never edit the shell.
A new feature adds its one line to the lists that gather every feature's scenes and fixtures (see "Fixtures" below and "Opening one screen alone").

- **What shows first** is decided in one place, `FirstScreen.decide`: setup
  not finished on this device shows onboarding, unless iCloud brought an
  account another device connected, which shows the second-device flow;
  otherwise the three tabs. A flow stays until it calls
  `AppModel.finishSetup()`. Before onboarding starts on a device, it first
  waits up to a few seconds for iCloud's first answer (`ICloudWait`, #106),
  so a returning user whose data is still on its way isn't taken for a new
  one. While a problem applies (`Problem.current`:
  Screen Time off, no GitHub account, every account to reconnect), its
  screen shows in place of the tabs. While the subscription has ended,
  "Subscription ended" shows in place of both (`.showsSubscriptionEnded()`,
  see [Features/Subscription/README.md](../Features/Subscription/README.md)).
  The root also reads Screen Time access from iOS on open and on each return
  (see [Features/Problems/README.md](../Features/Problems/README.md)).
- **The model.** `AppModel` reads everything screens need from the store and
  reloads when the store changes. Its `now` moves on at each quarter hour and
  at today's end, so screens keep up with the time while the app stays open.
  Read the time from `model.now`, never `Date()` or a screen's own
  `TimelineView`, so a fixture's clock stays fixed. Screens take it with
  `@Environment(AppModel.self)`, read its values, and write with
  `model.save(_:)`; they never touch storage or the network. Values worked
  out by a SharedKit function that is still a stub (today's count, the
  streak) are `nil` until that ticket lands. The streaks
  (`streaks`, with `streak` for the current one's length) and the year so far
  (`year`) are worked out there once per load; screens read them rather
  than call `Streaks.summary` or `Stats.yearSoFar`. So is today's kind of
  day (`todayKind`: counting, day off or lapsed), by the rule that closes a
  day (`DayProgress.kind`) and the lock's reading of the subscription
  (`SubscriptionLapse`); screens read it rather than check the counting days or the subscription
  themselves. Today adds to the streak only while it is a counting day.
  The synced repo list GitHub gave (`snapshot.repoCatalog`, empty until a
  device reads it) is in the snapshot too, for Settings and What counts. The live source,
  `StoreSource`, reads and writes the shared store (`SharedStore`) and
  reloads the model on its `didChange`, from the app or an extension. A
  save of settings or synced markers merges into what the store holds by
  each field's latest change (`Merge.settings`, `Merge.markers`); a device
  setup save is refused with `StoreSource.ChangedElsewhere` if the setup
  changed since the last load, and the screen tries again. After
  each save it decides the lock again, and after a settings save it tells
  the Worker the device's state if that changed (`Ingest.reportState`).
- **Routes.** `Route` names every pushed or presented screen. A screen opens
  one with `@Environment(Router.self)` and `router.show(.settings)`, and
  closes it with `router.dismiss()`; the route decides whether it is pushed,
  a sheet or full screen, and `RouteScreen` maps it to the feature's view.
- **The status bar.** A screen on a background of its own sets the status
  bar with `.statusBar(on: .light)` or `.dark` (`StatusBar.swift`); nil
  leaves it to the system. Of the screens in a window that set it, the
  last to arrive wins, so a full-screen cover sets its own over the screen
  below. It draws from a window above the app's that takes no touches and
  shows only while a screen asks, so nothing changes the app's light or
  dark: alerts, sheets and the keyboard keep the system's. A sheet over
  such a screen keeps the screen's status bar.
- **Links.** A widget opens `shipped://today` or `shipped://history`
  (SharedKit's `WidgetLink`; `AppTab(link:)` reads them). `RootView` hands
  it to `router.open(_:screen:problem:)`, which closes everything presented
  over the tabs and shows that tab at its root. The recap and "Streak ended"
  stay, since they play by themselves only once, often as the tap brings
  Shipped forward. While onboarding, the second-device flow, a problem
  screen or "Subscription ended" shows, a link does nothing.
- **The recap**: see
  [Features/Recap/README.md](../Features/Recap/README.md).
- **Fixtures** (`Shipped/App/Fixtures/`, debug builds only): named data for
  every state a screen draws, all on Thursday, December 17, 2026 at 2:00 PM.
  Every set-up fixture lists 14 repos, and `twoAccounts` switches two off.
  Each feature keeps its own in a `Fixture+<Feature>.swift` in its folder: the name, the data, and the list `Fixture.allCases` gathers.
  A ticket that needs another state adds it to its own feature's file, and any screen may use it; `Fixtures/Fixture+Shell.swift` holds the ones from before the split, and nothing is added there.
  A feature's first fixture adds its list's one line to `Fixture.allCases`, in alphabetical order.
- **Cards on Today**: see
  [Features/Today/README.md](../Features/Today/README.md).
- **Remote Config, analytics and haptics** go through
  `Services/RemoteFlags.swift` (typed keys, in the environment),
  `Services/Analytics.swift` (typed events that can carry no names or
  emails) and `Services/Haptics.swift` (`.haptic(.goalMet, trigger:)`).

## Opening one screen

In a debug build, launch arguments open any registered screen alone, on a
fixture, with no onboarding and no network:

| Arguments | Opens |
| --- | --- |
| `-scene today -fixture goalMet` | that scene on that fixture (the scene's first fixture if none is named) |
| `-fixture secondDevice` | the whole app on that fixture |
| `-scenes` | the list of every scene and fixture, to open one from, under a row naming the Worker this build talks to (`BackendEnvironment`) |

In Xcode, add them under the scheme's Run > Arguments; from the command line,
`xcrun simctl launch "$(scripts/ios-sim.sh)" me.isaacmoore.shipped -scene today -fixture goalMet`.
A lone screen follows its fixture's changes as the whole app does, so a debug
control that changes the fixture, such as Today's "Simulate commit", shows
its result at once. A preview does the same with `.onFixture(_:)`. Fixtures
exist in debug builds only, so wrap such a preview in `#if DEBUG`, or the
Release build fails:

```swift
#if DEBUG
#Preview { TodayScreen().onFixture(.threeOfFive) }
#endif
```

A screen registers in its feature's `SceneSet+<Feature>.swift`, in the feature's own folder, one line with its name, its ticket and the fixtures it should open on.
`SceneRegistry.sets` in `Shipped/App/SceneRegistry.swift` gathers them, one line per feature in alphabetical order, so a screen ticket never edits that file.
A feature whose state shows on another feature's scene, as a card does on Today, names the pair under `alsoOn` in its own file (`alsoOn: ["today": [.appsUnreadable]]`) instead of adding to the other feature's fixtures.
`ShippedTests/App/SceneRenderTests.swift` renders every registered scene on
each of its fixtures, at the default text size in light and the largest
accessibility size in dark, in seconds, so a new line is tested without
changing the test. The UI tests in `ShippedUITests/Scenes/` launch the app
only a few times: one scene alone, a simulated commit on it, and each first
screen.
