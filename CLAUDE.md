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
pnpm ios:test               # fastlane test, from the root

# Worker
pnpm --filter worker dev    # wrangler dev local
pnpm --filter worker test   # vitest
pnpm --filter worker deploy:prod # wrangler deploy (prod)

# iOS — from /ios
xcodegen                    # generate Shipped.xcodeproj from project.yml
bundle exec fastlane match development
bundle exec fastlane test   # build the app, run the SharedKit tests on this checkout's simulator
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

## Conventions

- **Commit messages** — include `Closes #<issue>` (or `Fixes #<issue>` for bugs) so
  GitHub auto-closes the issue on merge.
- TypeScript: strict; Zod validates every external input (GitHub webhook body, HTTP
  request bodies). Never trust unvalidated JSON.
- Swift: iOS 16 minimum, SwiftUI for all UI, `Codable` models in the Shared module.
  No force-unwraps in production code paths.
- Tests: Vitest for worker, XCTest for iOS. Every new pure function ships with unit
  tests; every external-facing handler ships with at least a happy-path and an
  error-path test.

## Way of working

Every issue or feature goes through these steps, in order:

1. **Plan** in plan mode. Make no edits until the user approves the plan. The plan
   names the tests and the local verification steps.
2. **Implement** on a feature branch, never on `main`. Tests ship with the change
   (see Conventions and Worktrees).
3. **Verify locally.**
   - JS/TS: `pnpm format:check`, `pnpm lint`, `pnpm typecheck`, `pnpm test`.
   - Swift: `pnpm ios:test`, which builds the app and runs the SharedKit tests on
     this worktree's own simulator.
   - App behaviour: run the app in that simulator and check it.
   - If a change depends on real Screen Time shielding and couldn't be checked on
     a device, say so in the pull request.
4. **Simplify**: run `/simplify` on the diff where reasonable, then verify again.
5. **Rebase**: commit locally, then rebase the branch onto the latest
   `origin/main` (see below).
6. **Ticket follow-ups**: anything found along the way that this change doesn't
   address (a nearby bug, a deferred refactor, an unhandled edge case) gets its
   own GitHub issue. A note in the final summary, the pull request description or
   a `TODO` comment isn't enough. Check for an existing issue first
   (`gh issue list --search`), then create each new one with `gh issue create`.
   Claude creates these itself. List the new issues, and any existing ones that
   already cover a follow-up, in the final summary. If there are none, say so.
7. **Ship**: stop there. The user types `/ship` to push the branch and open the
   pull request. Claude cannot start `/ship` itself.

## Worktrees

Each issue gets its own worktree, so several issues can be in progress at once and
an open pull request doesn't block the next one. The primary checkout stays on
`main`. The user dispatches each issue from there:

```sh
claude agents --permission-mode plan
```

- Name the worktree after the issue, as in `fix/23-sign-out-unshield`. Claude
  creates it under `.claude/worktrees/` and copies in the gitignored files listed
  in `.worktreeinclude`. If the branch comes out as `worktree-fix+23-…`, rename
  it to `fix/23-…` before the first commit.
- The `SessionStart` hook (`.claude/hooks/worktree-bootstrap.sh`) then runs
  `pnpm install`, `bundle install` and `xcodegen`, and sets the issue to In
  Progress on the
  [Shipped project board](https://github.com/users/rmsy/projects/4). It reads the
  issue number from the branch name; a branch with no number leaves the board
  alone. If the hook reports a failed step, run that step by hand first.
- The board moves an issue to Done when it closes, which is what the
  `Closes #<issue>` convention is for.
- The session has to start inside the worktree: the format, lint and verify hooks
  only cover the directory it started in.
- **Simulators**: every worktree has its own, named `Shipped-wt-<worktree>`.
  `scripts/ios-sim.sh` prints its UDID, creating it on first use. Use that
  simulator for `simctl` install, launch, push and screenshot, never the one that
  happens to be booted: other sessions are using theirs at the same time.
- **Shared, so one session at a time**: the Simulator app's window (clicking
  through UI) and the user's phone. Screen Time shielding only works on a real
  device. Ask the user before using either.
- The first Xcode build in a new worktree is a full build.

## Rebasing before shipping

Before `/ship`, the branch has to sit on the latest `main`. In order:

1. Run `git fetch --prune origin`. If `origin/<branch>` exists afterwards, the
   branch is already pushed. Don't go by `git status`: a pushed branch may have no
   upstream set.
2. For a pushed branch, check that `git log HEAD..origin/<branch>` prints nothing.
   If it prints commits, the remote has work this worktree lacks: stop and tell
   the user.
3. Run `git rebase origin/main`. If it stops on conflicts, resolve them and verify
   again. If the resolution isn't obvious, run `git rebase --abort` and tell the
   user.
4. If new commits came in, run `pnpm install`, and `xcodegen` from `/ios` if they
   touched `ios/project.yml` or added or removed Swift files, then verify again.
5. If the rebase moved a pushed branch, update its pull request. This is the only
   force-push Claude runs: always `--force-with-lease`, never plain `--force`, and
   never on `main`.

   ```sh
   git push --force-with-lease origin <branch>
   ```

## Remote and mutating actions

Never run anything that changes state outside this checkout. That includes:

- pushing to `main`, force-pushing, or merging a pull request
- `pnpm --filter worker deploy:prod` / `wrangler deploy`
- `pnpm --filter worker db:migrate:prod` or any other write to the production
  database
- creating, changing or deleting Cloudflare resources (`wrangler d1`,
  `secret put`, routes, domains)
- `fastlane beta`, or anything else that uploads to App Store Connect
- `fastlane setup` / `regen_profiles`, which create certificates and profiles in
  the Apple Developer portal and the signing repo
- changing the GitHub App, its webhook or its permissions
- `pnpm issue:start` or any other write to the project board (the worktree hook
  does it), and editing, closing or labelling issues

There are two exceptions:

- The pull request flow: pushing a feature branch and opening or updating its
  pull request. That includes `git push --force-with-lease` on a feature branch
  that was rebased after it was pushed (see "Rebasing before shipping").
- Creating GitHub issues for follow-ups with `gh issue create` (see "Way of
  working"). This covers creating the issue only.

When one of the other actions is needed, stop and give the user the exact command
to run.

## Footguns (things we've actually hit)

- **`ios/project.yml` is the source of truth for the Xcode project.** Never
  hand-edit `ios/Shipped.xcodeproj/project.pbxproj` — it's gitignored and blown
  away by every `xcodegen` run. SPM packages, target dependencies, and
  build-phase scripts all go in `project.yml`. Third-party installers (Sentry
  wizard, etc.) patch the pbxproj by default — port their changes into
  `project.yml` and re-run `xcodegen`.
- **Sentry is linked + initialised in the main `Shipped` app only.** The
  `ShieldAction`, `ShieldConfig`, and `DeviceActivityMonitor` extensions run
  under a ~6 MB memory cap, and sentry-cocoa's minimum footprint is ≥1 MB
  ([#4756](https://github.com/getsentry/sentry-cocoa/issues/4756) — users have
  reported OOM crashes in `DeviceActivityMonitor` specifically). Linking
  without calling `SentrySDK.start` in each extension is pure bloat; adding
  `start` calls risks OOM on the hot unlock path. Don't add Sentry to
  extensions without a concrete debugging need and a plan for the memory
  cost.
