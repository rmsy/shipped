# Ingest

**Ingest** (`ios/Shared/Ingest/`, #99).
A push (`PushApplier`) and the catch-up from the Worker's 7-day log (`CatchUp`) take commits in the same way, in one store write that only ever adds, so a catch-up never re-locks what a push unlocked.
The catch-up runs on open and foreground, from background refresh and when a push says commits were left out, and decides the lock when it added something.
Each arrival, and each settings save in the app, then tells the Worker the device's state if it changed.
The app sets `Ingest.client` at launch; a process without one never calls the Worker, except the shield's button, which reads the log with the app's saved App Check token (`AppCheckTokenShare`).
See `ios/Shared/Ingest/README.md`.
