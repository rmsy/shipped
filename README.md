# Shipped

Gate your distracting apps behind your own GitHub contributions.

Shipped is an iOS app that uses Apple's Family Controls, ManagedSettings, and
DeviceActivity frameworks to shield user-selected apps until you've met a daily
GitHub goal you configured for yourself — a number of commits, optionally filtered
by organization and repository. A thin Cloudflare
Worker receives GitHub webhook events and forwards them to the device as silent APNs
pushes carrying a compact event descriptor, so unlocks happen within seconds and work
even when the device can't reach GitHub directly.

## Layout

| Path      | What                                                               |
| --------- | ------------------------------------------------------------------ |
| `ios/`    | Xcode project (xcodegen), SwiftUI app + 5 extensions, fastlane.    |
| `worker/` | Cloudflare Worker: Hono + Zod + Vitest. D1-backed device registry. |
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

## Docs and design

The v1 product is described in three docs, kept as Claude artifacts rather than in
this repo. Only Isaac's account can open them.

- [Requirements](https://claude.ai/artifact/Bbj1L9gUNqibnwkFTbT1Ng): what the app does
  and why, with the decision log.
- [Architecture](https://claude.ai/artifact/LW9vdxhrXek4rVs197f3Kq): the target
  design.
- [Ticket plan](https://claude.ai/artifact/971cJxwqRpM8CLUCJGU4HT): how the work is
  split into tickets and waves.

The approved screens are in the
[design reference](https://claude.ai/artifact/FF7RQU8ftUWAkwS13upGgg) and the
[onboarding prototype](https://claude.ai/artifact/HmWMkkUrLBCncWk8Thy19D).

Work is tracked as issues on the
[Shipped project board](https://github.com/users/rmsy/projects/4).
