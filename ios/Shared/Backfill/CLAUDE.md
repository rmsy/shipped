# Backfill

**Reading GitHub on the device (#103)** (`ios/Shared/Backfill/`, calls in `Backend/GitHubHistory.swift`): only a device that holds a GitHub token reads GitHub, for three things: `Baseline` (the 28 days before setup, for the goal step only, never stored), `GapFill` (holes older than the Worker's 7-day log, noticed by the log's `asOf` and added through `Arrival`) and `RepoList` (the synced `RepoCatalog`, written only when every linked account could be read).
An expired token stops them quietly.
The app's entry points are on `Backfill`.
See `ios/Shared/Backfill/README.md`.
