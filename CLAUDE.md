# Shipped — agent context

iOS app that uses Family Controls / ManagedSettings / DeviceActivity to shield
user-selected apps until a daily GitHub contribution goal is met. A thin Cloudflare
Worker relay forwards GitHub webhooks to the device as silent APNs pushes carrying a
compact event descriptor.

## Layout

- `/ios` — Xcode project (generated via xcodegen from `project.yml`), Swift sources,
  extensions, fastlane. See `ios/README.md`.
- `/worker` — Cloudflare Worker (Hono + Zod + Vitest). See `worker/README.md`.
- `/docs/ENTITLEMENT_REQUEST.md` — Apple Family Controls entitlement request template
  and status tracker.
- Root — pnpm workspace, husky + lint-staged + prettier, plus the full design doc in
  the plan file.

## Commands

```bash
# Root
pnpm install                # bootstrap the workspace + husky hooks
pnpm lint                   # lint all JS/TS packages
pnpm test                   # run all JS/TS tests
pnpm typecheck              # typecheck all JS/TS packages
pnpm format                 # prettier --write across repo

# Worker
pnpm --filter worker dev    # wrangler dev local
pnpm --filter worker test   # vitest
pnpm --filter worker deploy # wrangler deploy (prod)

# iOS — from /ios
xcodegen                    # generate Shipped.xcodeproj from project.yml
bundle exec fastlane match development
bundle exec fastlane scan   # tests
bundle exec fastlane beta   # TestFlight
```

## Architecture crib notes

- **Source of truth for goals/filters/progress**: the device only. The Worker is a
  near-stateless relay — it stores only `(apns_token, github_login, installation_id)`
  rows.
- **Silent pushes carry a compact event descriptor** (`kind`, `repo`, `org`,
  `actor`, `author`, `delta`, `id`). The device applies the descriptor atomically
  (filter → increment → eval → unshield). This means unlock works even when GitHub
  REST is unreachable.
- **Reconciliation** (on foreground / `BGAppRefreshTask` / ShieldActionExtension tap)
  overwrites local counts with authoritative GitHub totals, correcting any drift from
  missed pushes.
- **No alert-notification permission is requested.** The app uses only silent
  `content-available: 1` background pushes, which do not require user consent.

## Security

Per project policy, run `snyk_code_scan` on new or modified first-party code in
Snyk-supported languages and fix any findings before merge.

## Conventions

- TypeScript: strict; Zod validates every external input (GitHub webhook body, HTTP
  request bodies). Never trust unvalidated JSON.
- Swift: iOS 16 minimum, SwiftUI for all UI, `Codable` models in the Shared module.
  No force-unwraps in production code paths.
- Tests: Vitest for worker, XCTest for iOS. Every new pure function ships with unit
  tests; every external-facing handler ships with at least a happy-path and an
  error-path test.
