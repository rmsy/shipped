# Extensions

An extension reads the shared store; it never touches CloudKit or RevenueCat, and never links Sentry (see "Footguns" in the root `CLAUDE.md`).
The notes of the modules the extensions call load here too:

- The store: @../Shared/Store/CLAUDE.md
- The lock, which `DeviceActivityMonitor` and `ShieldAction` run: @../Shared/Lock/CLAUDE.md
- Ingest, which `NotificationService` and `ShieldAction` call: @../Shared/Ingest/CLAUDE.md
