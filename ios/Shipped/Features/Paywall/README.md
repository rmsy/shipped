# Paywall and subscriptions

Paths are from `ios/`.

The paywall (#52) is onboarding's step 12; opened as `Route.paywall` it has
Close. "Subscription ended" (#124) sells the plans itself, through the same
`PaywallModel` (see [Subscription](../Subscription/README.md)). The
subscription service it buys through is
`Shipped/Services/Subscriptions.swift`.

Outside onboarding the paywall draws its own orange and sets the status bar
for it (`.statusBar(on: .light)`) on that background alone (#412). In
onboarding it sets nothing, since a request, even nil, would win over the
flow's.

Close's bar has the same orange behind it, up to the top of the screen, so
nothing that scrolls draws under Close or the clock (#436).

## The subscription state

`Subscriptions.shared.start()` runs once, from `AppDelegate`, on a normal
launch (never on fixtures). It picks a backend:

- **RevenueCat** (`RevenueCatBackend`) when `RevenueCat-Info.plist` in this
  folder holds the public SDK key (`PublicSDKKey`, `appl_…`). The key is
  public, made to ship inside the app, and is kept the way
  `GoogleService-Info.plist` is. RevenueCat runs in the main app only.
- **StoreKit 2 directly** (`StoreKitBackend`) when the key is empty, and in
  a debug build launched with `-storeKit`, as the UI tests are.

It reads the state once, then follows every change (renewals, refunds, an
approved Ask to Buy), and `record`s each: it writes `SubscriptionState` to
the shared store (`.subscription`) when the status or a date changed, then
runs `LockEnforcer`. An answer to an older question never replaces a newer
one. The lock and the extensions read that file; nothing but the app reads
RevenueCat.

How each backend's answer maps to the contract (`SubscriptionMapping`, pure
and tested):

| RevenueCat entitlement | StoreKit status | State |
| --- | --- | --- |
| none | none | `none` |
| active, trial period | subscribed, free trial offer | `trial` |
| active (a tester's lifetime grant: no expiry) | subscribed | `active` |
| active with a billing issue | in grace period | `gracePeriod`, ending at its expiry |
| inactive, billing issue, not cancelled | in billing retry | `billingRetry` |
| inactive | expired or revoked | `expired` |

The entitlement is named `shipped` in RevenueCat (#51); the plans are
`me.isaacmoore.shipped.yearly` and `me.isaacmoore.shipped.monthly`.

### The plan

The contract's state doesn't say which plan, so the service keeps it in
memory, as `Subscriptions.shared.plan` (`CurrentPlan`, observable), for
Settings and the Subscription page through `AppModel.plan` (#272). Each
answer comes with it (`SubscriptionReading`): the entitlement's product
in RevenueCat, the best subscription's product in StoreKit, whatever the
state. An active entitlement that never expires and isn't a plan's
product is `lifetime` (a tester's grant). Anything else is no plan. The
paywall records a purchase's or a restore's state alone; its plan comes
through the backend's readings, which RevenueCat's stream reports and the
StoreKit backend sends to the service alone (`readingChanges`, not
`stateChanges`, so the paywall never takes its own restore for an
approval). Offline at launch the plan stays
unknown until an answer comes (RevenueCat answers from its cache; StoreKit
doesn't), and Settings shows how the subscription stands instead.

### The trial reminder

One local notification two days before a free trial ends (`TrialReminder`).
The service schedules it whenever the state it records is a trial with an
end date, however the trial got here: bought on the paywall, an Ask to Buy
approved after a relaunch, restored on another device, an offer code
redeemed outside the app (#287). It names the price the trial goes on to
when the plan is known, and says only when the trial ends until then; once
the plan arrives it is scheduled again with the price. A refresh of the same
trial doesn't schedule it again, a new end date moves it, and a state that
isn't a trial (it ended or converted) removes it. Until a launch has
recorded a state (offline, say), the reminder is left as it is. Updates run
one after another, so a removal never lands before an add already under way.

It is scheduled only with notifications allowed, and scheduling never asks:
with permission not granted nothing is scheduled. The service tries again
each time the app becomes active (notifications allowed in Settings) and
when the reminder's step (12c) gets permission. That step, here and on
"Subscription ended", calls `PaywallModel.allowReminder(asking:)`, which
asks through `NotificationService.askForTrialReminder()` (#429) and so
never changes the notification choice; `TrialReminder` only reads what iOS
allows. A new launch on the same trial schedules it once more, replacing
the one before (same identifier).

## The paywall

`PaywallScreen` draws boards 12 and 12b from `PaywallModel`: the plans come
from the backend, in the user's currency, and every line about a price is
built from them in `PaywallText` (the trial's length and whether this user
can still have it included). Yearly is selected to start.

- A purchase that goes through records the state and ends the step, which
  in onboarding saves `.setupFinished`, so the first lock decision runs then.
  Cancelled stays quietly; pending (Ask to Buy) says so and goes on by
  itself once approved; a failure says so.
- Restore ends the step if a subscription still works, and otherwise says
  there's nothing to restore. A restore that finds one also ends any wait
  for an Ask to Buy approval, so the restored state, which RevenueCat's
  stream reports again, is never taken for the approval: no trial reminder
  and no 12c follow it (#336). One that finds nothing keeps the wait.
- While a purchase waits for approval, the screen follows the store
  (`PaywallModel.followApproval`): it listens, then reads the state once.
  A state the store reports while a restore or another purchase runs is
  let pass, so the screen follows afresh once each of them ends
  (`approvalWait`), and an approval that landed meanwhile still ends the
  step (#347).
- **The trial reminder's permission** (board 12c): after a purchase or an
  approval that starts a free trial, if the user chose Never for
  notifications and iOS hasn't been asked, 12c asks, for this reminder only.
  If iOS allows it, the service schedules the reminder then. Back from 12c
  returns to the paywall. The paywall never schedules the reminder itself
  (see "The trial reminder" above).
- Terms is Apple's standard EULA and Privacy is the Worker's `/privacy`,
  until #42 gives Shipped its own pages. `PaywallLinks.terms` and
  `.privacy` are the app's only copy of the two addresses.
- "Subscription ended" draws the paywall's own parts (#340): `PlanRow` in
  its compact form (no trial line, the price in footnote), `PaywallRule`
  and `PaywallLinks`, all coloured by `\.onboardingSurface`, and
  Settings › Subscription uses its `RestoreLink`. Their strings are in
  `Paywall.xcstrings` alone.

## Testing

On fixtures (previews, render tests, `-scene paywall`), `FixtureBackend`
sells the plans at their US prices at once, and nothing is recorded.
`-storeKit` sells them through StoreKit and the scheme's
`ShippedUITests/Shipped.storekit` instead; `-notifications
allowed|notAsked|denied` fixes what iOS says about notifications.
`ShippedUITests/Paywall/` buys, cancels, fails, waits for Ask to Buy and
restores with an `SKTestSession` on that file. `-scene trialReminder` opens
board 12c alone.
