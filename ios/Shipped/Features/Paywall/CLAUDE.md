# Paywall and subscriptions

**Subscriptions (#52).**
`Services/Subscriptions.swift` starts once at launch (RevenueCat when `Features/Paywall/RevenueCat-Info.plist` has the public key, StoreKit 2 alone when not), and writes every change of the subscription state to the store, then runs `LockEnforcer`.
The plan (yearly, monthly, lifetime) isn't in the contract: the service keeps it in memory and screens read `AppModel.plan` (#272).
It also schedules the trial reminder for any trial it records, and removes it when the trial ends (#287).
Extensions read the store, never RevenueCat.
See `ios/Shipped/Features/Paywall/README.md`.
