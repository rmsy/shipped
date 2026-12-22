# Lock

**The lock** (`ios/Shared/Lock/`, #98).
Every entry point calls `LockEnforcer.run`, which closes any day that ended without a close, runs the pure `LockDecision` and puts the shield up or takes it down (apps, categories and websites).
It also registers the day-end `DeviceActivity` schedule again when the day end or time zone changed.
A device locks only once onboarding finished on it (`LockEnforcer.finishSetup`), and it has picks and a linked GitHub account.
See `ios/Shared/Lock/README.md`.
