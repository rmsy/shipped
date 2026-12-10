# Shipped

Gate your distracting apps behind your own GitHub contributions.

Shipped is an iOS app that uses Apple's Family Controls, ManagedSettings, and
DeviceActivity frameworks to shield user-selected apps until you've met a daily
GitHub goal you configured for yourself — a number of commits, PRs closed, and/or
issues closed, optionally filtered by organization and repository. A thin Cloudflare
Worker receives GitHub webhook events and forwards them to the device as silent APNs
pushes carrying a compact event descriptor, so unlocks happen within seconds and work
even when the device can't reach GitHub directly.

## Layout

| Path      | What                                                               |
| --------- | ------------------------------------------------------------------ |
| `ios/`    | Xcode project (xcodegen), SwiftUI app + 4 extensions, fastlane.    |
| `worker/` | Cloudflare Worker: Hono + Zod + Vitest. D1-backed device registry. |
| `docs/`   | Apple entitlement request template & status.                       |
| root      | pnpm workspace + husky + lint-staged + prettier.                   |

## Getting started

```bash
pnpm install                           # installs deps, sets up git hooks
pnpm --filter worker test              # run Worker tests
cd ios && xcodegen                     # generate the Xcode project
open ios/Shipped.xcodeproj
```

See `CLAUDE.md` for the architecture overview and `ios/README.md` / `worker/README.md`
for the per-package quickstarts.

## Design doc

See `~/.claude-personal/plans/i-want-to-create-misty-sparkle.md` on Isaac's Mac for the
full technical design (context, architecture, per-phase plan, verification, and open
risks).
