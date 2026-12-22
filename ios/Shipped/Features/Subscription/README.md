# Subscription

Paths are from `ios/`.

What the app shows when a renewal payment fails or the subscription ends,
and Settings › Subscription (#124). Buying, restoring and keeping the state
in the store belong to the paywall and the subscription service: see
[Paywall/README.md](../Paywall/README.md).

## How it stands

`SubscriptionStanding` reads the state the store holds (`SubscriptionState`)
at the model's `now`, and every screen here asks it. Ended follows the
lock's rule, `SubscriptionLapse`, never the status alone:

| State | Standing | What shows |
| --- | --- | --- |
| nothing read yet | unknown | the tabs |
| trial, active (even past its date) | trial, active | the tabs |
| active with no end date | lifetime | the tabs; the page says lifetime access |
| grace period, before its end | payment problem | the tabs, with the payment card on Today once |
| grace period past its end, billing retry, expired, never subscribed | ended | "Subscription ended" |

Billing retry after the grace period counts as ended (Isaac, December 17,
2026): nothing locks, and the days are lapsed. Apple may still collect the
payment then, so "Subscription ended" also offers Apple's payment details
while it retries. Offline, the store keeps the last state read, so nothing
here ends a subscription before its known end date.

## Subscription ended

The shell puts `.showsSubscriptionEnded()` (`SubscriptionGate`) on the
tabs: while the subscription has ended, `SubscriptionEndedScreen` (board
SubEnded) shows in their place, and in place of a problem screen too, since
nothing locks. It sells the two plans through `PaywallModel.forSubscription`,
the paywall's model and backend, and draws them with the paywall's plan
row, rule and Restore · Terms · Privacy links (see
[Paywall/README.md](../Paywall/README.md)). A purchase, a restore, or a payment Apple
collects later reaches the store through the subscription service, which
runs the lock decision; the screen then goes, closing anything presented
over the tabs, and the tabs come back on Today. It stays while a purchase
runs, and while a never-subscribed user who just started the yearly trial
sees the paywall's trial reminder step (`TrialReminderStep`). Before the purchase, a line says when resubscribing locks the apps
again (`SubscriptionEndedRules`, the lock's own decision with a subscription
that works). It asks for a dark status bar on its orange (`.statusBar(on:)`),
as the orange onboarding steps do.

## The payment card on Today

`PaymentProblemCard.offer` is Today's line in `TodayCardSources.all`
(urgency `attention`). Update payment opens Apple's payment details
(`https://apps.apple.com/account/billing`); either choice puts the card
away for that payment problem, keyed by the day its grace period ends in
`SyncedMarkers.dismissedMessages`, so every device hides it.

## Settings › Subscription

`SubscriptionScreen` is the Payment problem board during a payment problem;
in other states (not drawn) it has its own headline. It shows the plan, the
day the trial or paid period ends (the contract doesn't say whether it
renews, so it says "Paid through"), Apple's Manage Subscriptions sheet and
Restore. The plan isn't in `SubscriptionState`: the screen reads
`AppModel.plan` (#272), and leaves the row out while it isn't known.
Lifetime access has no plan row and nothing to manage.

## Testing

Fixtures `paymentProblem`, `billingRetry` (a lapsed week behind today) and
`lifetime`; scenes `subscription` and `subscriptionEnded`, and `today` on
`paymentProblem` for the card. On a fixture the subscription service
writes nothing, so `FixtureSubscription` (debug builds) puts what a
purchase or restore reports into the fixture, and under `-storeKit` each
change StoreKit reports too. `ShippedUITests/Subscription/` launches the
whole app on those fixtures and buys and restores with an `SKTestSession`.
