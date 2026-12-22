# Notifications

**Notification permission** is asked only for a choice that notifies (#120): `ios/Shipped/Services/Notifications.swift` is the one place that reads it, asks for it and tells the Worker this device's push mode.
Unlock never needs it: commits arrive as silent `content-available: 1` pushes, which need no permission, and connecting GitHub never asks for it.
When iOS has notifications off, only that device goes quiet: the synced choice stays, and Notifications says so.
The trial reminder is a local notification, scheduled only once notifications are allowed; after the paywall, it asks only when the choice is Never and iOS hasn't been asked, through the service (#52, #287, #313).
Onboarding's step 11 asks through it too, and a decline there keeps the picked choice (#313).
See `ios/Shipped/Features/Notifications/README.md`.
