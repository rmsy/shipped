# Ingest

Paths are from `ios/`.

`Shared/Ingest/` takes counted commits in on the phone: from a silent push,
and from the Worker's 7-day log when Shipped opens, from background refresh
and from the shield's button (#100). Both paths add commits the same way, so a
commit counts once whichever way it came, and neither can lower a count.

- **One way in** (`Arrival`). In one store write: each commit is filed into
  the day it was first pushed and the day it landed (`DayLedger.filing`),
  keeping its co-authors exactly as they arrived; account state changes are
  applied to the linked accounts (a removed account stays removed, an unknown
  one is ignored); the "commits didn't count" notice is kept in
  `DeviceMarkers`. A day that already closed gains the commit and keeps its
  close. Today's record notes when its goal was first met, once. A day written
  by a newer app is left alone.
- **A push** (`PushApplier`), in two steps so the handler applies it before
  awaiting anything. `apply(userInfo:)` takes it in and runs
  `LockEnforcer.run(.push)`. A payload of an unknown version, or one that
  fails to decode, changes nothing and asks for a catch-up; so does `more`.
  `complete(_:)` runs that catch-up or reports the device state, and says
  whether anything new arrived. The app's handler gives it 25 seconds, then answers iOS with what
  the push itself brought.
- **The catch-up** (`CatchUp.run`) asks the log with this device's link keys
  (#102) for what was written since the last answer's `asOf`, or for all 7
  days the first time and after an account was linked since (allowing an
  hour for the phone's clock). It is skipped within a minute of the last one
  unless forced, and does nothing when offline. An account whose key the
  Worker refused is marked as needing reconnecting, and the `asOf` isn't
  moved on, so its rows come back once the key works. One request, so an
  extension can run it. When it adds something it decides the lock, before
  the device state call; its callers decide it again, which covers a
  catch-up that couldn't run.
- **The device state** (`DeviceStateReport`): after each arrival, the device
  tells the Worker its push mode, commits left and "goal met until" (the day
  end, once today's goal is met) if they differ from what the Worker last
  accepted (`DeviceMarkers.reportedState`), one report at a time in each
  process. A failed call is sent at the next arrival. Today is judged by its
  commits, as the lock judges it. A settings save in the app (a new goal,
  day end or days off) reports too, through the public `Ingest.reportState`,
  so a raised goal withdraws "goal met until" without waiting for a commit.
- **The Worker client** is `Ingest.client`, set by the app at launch with App
  Check.
  A process that hasn't set it doesn't call the Worker, except the shield's button, which reads the log with the App Check token the app last saved (see "App Check for the shield's button" in [Backend](../Backend/README.md)).
  Each path opens
  the store through `Ingest.openStore()`, which installs the widget reload
  (#126).

The calls themselves are in `Shared/Backend/Log.swift` and `DeviceState.swift`,
sent through `WorkerClient` (see [Accounts](../Accounts/README.md)).
Background refresh is registered in `Shipped/Services/BackgroundRefresh.swift`,
about hourly; foreground catch-ups come from `StoreSource.refresh`.

Tests are in `SharedKitTests/Ingest/`, over a store in a temporary folder with
a fake log and a fake shield.
