# Emergency pass

**The emergency pass** (`ios/Shared/Pass/`, #101): one a week from Monday at the day end, one hour from use, stored as a synced `PassUse`; two uses in a week merge to the earlier.
It never touches a day's record.
Using it registers a one-off `DeviceActivity` (`shipped.pass`) whose end re-runs `LockEnforcer`, and starts the Live Activity on that device.
See `ios/Shared/Pass/README.md`.
