# Shipped — agent context

iOS app that uses Family Controls / ManagedSettings / DeviceActivity to shield
user-selected apps until a daily GitHub contribution goal is met. A thin Cloudflare
Worker relay forwards GitHub webhooks to the device as silent APNs pushes carrying a
compact event descriptor.

## Layout

- `/ios` — Xcode project (generated via xcodegen from `project.yml`), Swift sources,
  extensions, fastlane. See `ios/README.md`.
- `/worker` — Cloudflare Worker (Hono + Zod + Vitest). See `worker/README.md`.
- `/scripts` — the project board, simulator pool and CI helper scripts.
- `/contract` (from #86) — the wire formats the app and the Worker share, with the JSON fixtures
  both test suites decode. See `contract/README.md`.
- `/docs/findings` — what a device or network check found, one Markdown file per check.
- Root — pnpm workspace, husky + lint-staged + prettier.

The v1 product and its design live outside the repo, as Claude artifacts:

- [Requirements](https://claude.ai/artifact/Bbj1L9gUNqibnwkFTbT1Ng): what the app
  does, and the decision log.
- [Architecture](https://claude.ai/artifact/LW9vdxhrXek4rVs197f3Kq): the target
  design. The "Architecture crib notes" below describe the code as it is; the ticket
  that changes a fact there updates its note.
- [Ticket plan](https://claude.ai/artifact/971cJxwqRpM8CLUCJGU4HT): the waves and how
  the tickets fit together.
- The design reference and the onboarding prototype: see "Design".

## Design

- [Design reference](https://claude.ai/artifact/FF7RQU8ftUWAkwS13upGgg): every
  approved v1 screen (approved December 15, 2026).
- [Onboarding prototype](https://claude.ai/artifact/HmWMkkUrLBCncWk8Thy19D): the
  onboarding flow, step by step.

Sessions that work tickets run as Isaac, so they can open these directly. A ticket
links a board as `#artboard-<Name>`. To open one, list the artifact's files with the
artifact tools (`list_files`) and read `project/<Name>.dc.html` with `read_file`;
`project/canvas.json` lays the boards out. The boards are not copied into this repo,
which is public.

- The boards are reference only: build each screen natively in SwiftUI, to match.
- Where a screen and a decision differ (in the requirements doc, the architecture doc
  or the ticket), the decision wins.
- All copy on the boards is a placeholder (see "UI copy").
- A session that cannot open the artifacts stops and says so. It never builds a screen
  from the ticket's text alone.

On the boards but design only, not built in v1:

- Year in review and the year card: its number, Apple Wallet and the mailed card.
- "App icon: Ember" in Settings, and "a new app icon" in After the goal.

## Commands

```bash
# Root
pnpm install                # bootstrap the workspace + husky hooks
pnpm lint                   # lint all JS/TS packages
pnpm test                   # run all JS/TS tests
pnpm typecheck              # typecheck all JS/TS packages
pnpm format                 # prettier --write across repo
pnpm ios:test               # fastlane test, from the root
pnpm ios:uitest             # fastlane uitest, from the root
pnpm issue:start <n>        # set issue n to In Progress on the board

# Worker
pnpm --filter worker dev    # wrangler dev local
pnpm --filter worker test   # vitest
pnpm --filter worker deploy:prod # wrangler deploy (prod)
pnpm --filter worker deploy:staging # wrangler deploy --env staging
pnpm --filter worker db:migrate:staging # migrations on staging's D1

# iOS — from /ios
xcodegen                    # generate Shipped.xcodeproj from project.yml
bundle exec fastlane match development
bundle exec fastlane test   # build the app, run SharedKitTests and ShippedTests on this checkout's simulator
bundle exec fastlane uitest # run ShippedUITests, with the StoreKit test file, on that simulator
bundle exec fastlane audit  # the accessibility audit; TEST_RUNNER_AUDIT_SCENES="today share" for some scenes
bundle exec fastlane build_for_testing # build for both lanes; then add without_building:true to a lane, as CI does
bundle exec fastlane beta   # TestFlight
```

## Architecture crib notes

- **Two Worker environments** (#137): production (`shipped`) at the top of
  `worker/wrangler.toml` and staging (`shipped-staging`, its own D1 and GitHub
  App) under `[env.staging]`. Debug builds of the app are to talk to staging,
  Release builds to production, but every build stays on production until
  `BackendEnvironment.debugBuildsUseStaging` is on; `ios/Shared/Backend/Environment.swift`
  (`BackendEnvironment`) is the one place the app names the Worker's address
  and the GitHub App. Every release goes to staging first. See "Environments"
  in `worker/README.md`.
- **Source of truth for goals/filters/progress**: the device only. The Worker is a
  near-stateless relay. Its v1 schema (#89, `worker/migrations/0002_v1.sql`) keeps
  linked accounts with hashed link keys, keyed email hashes and installations,
  devices and their links, and the 7-day log; never a GitHub token, an email
  address or a commit message. See `worker/README.md`.
- **Silent pushes carry counted commits** in the contract's push payload
  (`contract/README.md`): commit ID, repo, branch, default branch, both arrival
  times, weight and the first line of the message. The device adds them to its day
  records and decides the lock itself, so unlock works even when GitHub REST is
  unreachable. The Worker counts each push once (`worker/src/counting.ts`,
  #91), writes it to the 7-day log and sends the same records; see "Counting"
  in `worker/README.md`.
- **Ingest** (`ios/Shared/Ingest/`, #99). A push (`PushApplier`) and the catch-up
  from the Worker's 7-day log (`CatchUp`) take commits in the same way, in one store
  write that only ever adds, so a catch-up never re-locks what a push unlocked. The
  catch-up runs on open and foreground, from background refresh and when a push
  says commits were left out, and decides the lock when it added something. Each
  arrival, and each settings save in the app, then tells the Worker the device's
  state if it changed. The app sets `Ingest.client` at launch; a process without
  one never calls the Worker. See
  `ios/Shared/Ingest/README.md`.
- **Counting** (`ios/Shared/Counting/`, #95) is pure: callers pass the time zone and
  settings, and nothing there reads a clock or the store. A commit is filed into the
  day it was first pushed and the day it landed (`DayLedger.filing`), and
  `DayProgress` counts it on one of them by its repo's branch rule. An ended day
  answers from its `close`, so later setting changes never rewrite it, except a
  moved day end or time zone: the lock run files recent days again and works the
  closed day before out again (`DayRefiler`, #159).
  Whole-day arithmetic on `DayKey` (the day before or after, days between, the
  weekday, the start of a week) lives in `DayMath.swift` (#156), and turning a
  `DayKey` into a `Date` and back (`noon(in:)`, `time(minutesAfterMidnight:in:)`,
  `DayKey(containing:in:)`, `DayBoundary.clock(at:in:)`) in
  `DayBoundary.swift` (#252, #301); use them rather than a `Calendar`.
- **Wave 0 left stubs.** The 0.1 counting pipeline (`Reconciler`, `EventApplier`,
  `GoalEvaluator` and the rest) is gone (#86). Every shared module has a stub at its
  final path that throws `NotImplemented` naming its ticket (#94 to #105), so until
  wave 1 fills them the app builds but counts and locks nothing.
- **App shell (#88).** `ios/Shipped/App/` decides what shows first, owns the tabs
  and `Route`s, and gives screens `AppModel` through the environment. Each screen
  has a stub at `ios/Shipped/Features/<Feature>/` naming its ticket, and opens alone
  with `-scene <name> -fixture <name>` in a debug build. See
  `ios/Shipped/App/README.md`.
- **Onboarding (#108).** `Features/Onboarding/Flow/` runs the 13 steps, saves
  progress on this device after each, and skips steps already satisfied. Step
  tickets register their view in `OnboardingSteps.swift`. Setup is finished
  (`.setupFinished`) when the paywall step completes, not before, so nothing
  locks earlier; Go ship stays until a tab is picked. See
  `ios/Shipped/Features/Onboarding/README.md`.
- **Second device (#106).** `Features/SecondDevice/` welcomes back a device
  that finds an account from iCloud, runs onboarding's Screen Time and apps
  steps there, then finishes setup; "Start fresh instead" sets the synced
  start-fresh marker and runs onboarding from the goal. The shell wraps
  onboarding in `ICloudWait`, which waits up to 5 seconds for iCloud's first
  answer (`AppModel.ICloudSync.hasAnswered`). See
  `ios/Shipped/Features/SecondDevice/README.md`.
- **One shared store** (`SharedStore`, #94) holds everything the app and its
  extensions share, in the app group: one file per value and per day, synced and
  device-only data in separate folders. Read it freely; change it only with
  `write` or `update`, which hold a lock across processes. Day records are
  add-only. Its `didChange` notification reaches every process. The app reads it
  through `StoreSource`.
- **Widgets** (#126 Lock Screen, #127 Home Screen) draw from `WidgetModel`
  (and `WidgetWeek` for This week) in `ios/Shared/Widgets/` and read the
  store only. `WidgetRefresh` reloads them after a write that changes what
  they show, in whichever process wrote: `SharedStore.open()` installs it
  (#201), so a new writer needs no call of its own. A widget tap opens
  `shipped://today` or `shipped://history`, which the app's `Router` opens
  as that tab.
- **The lock** (`ios/Shared/Lock/`, #98). Every entry point calls
  `LockEnforcer.run`, which closes any day that ended without a close, runs the
  pure `LockDecision` and puts the shield up or takes it down (apps, categories
  and websites). It also registers the day-end `DeviceActivity` schedule again
  when the day end or time zone changed. A device locks only once onboarding
  finished on it (`LockEnforcer.finishSetup`), and it has picks and a linked
  GitHub account. See `ios/Shared/Lock/README.md`.
- **iCloud sync** (#105): the app alone (`Services/CloudSync.swift`, Apple's
  `CKSyncEngine`) syncs the store's synced side with the user's CloudKit private
  database, one record per day, setting, account, pass use and dismissal.
  Records and merge rules live in `ios/Shared/Sync/` and are pure: a merge never
  drops a commit or lowers a count, each setting takes its latest change.
  Extensions never touch CloudKit. See `ios/Shared/Sync/README.md`.
- **The emergency pass** (`ios/Shared/Pass/`, #101): one a week from Monday
  at the day end, one hour from use, stored as a synced `PassUse`; two uses
  in a week merge to the earlier. It never touches a day's record. Using it
  registers a one-off `DeviceActivity` (`shipped.pass`) whose end re-runs
  `LockEnforcer`, and starts the Live Activity on that device. See
  `ios/Shared/Pass/README.md`.
- **Subscriptions (#52).** `Services/Subscriptions.swift` starts once at
  launch (RevenueCat when `Features/Paywall/RevenueCat-Info.plist` has the
  public key, StoreKit 2 alone when not), and writes every change of the
  subscription state to the store, then runs `LockEnforcer`. The plan
  (yearly, monthly, lifetime) isn't in the contract: the service keeps it
  in memory and screens read `AppModel.plan` (#272). It also schedules the
  trial reminder for any trial it records, and removes it when the trial
  ends (#287). Extensions read the store, never RevenueCat. See
  `ios/Shipped/Features/Paywall/README.md`.
  While it has ended by the lock's rule (`SubscriptionLapse`; billing retry
  after the grace period counts), the app shows "Subscription ended" in
  place of the tabs (#124, `ios/Shipped/Features/Subscription/`).
- **Linked accounts (#102)** (`ios/Shared/Accounts/`). "Connect GitHub"
  (`GitHubConnect`) installs the GitHub App, runs Shipped's own PKCE sign-in and
  links the account with the Worker. Its link key is a synchronisable keychain
  item, so iCloud Keychain carries it to the user's other devices; the GitHub token
  stays on the device that signed in; the account itself is in the synced
  settings. `PushRegistration` registers the device with every key it holds
  whenever they, the push token or the push environment (read from the
  provisioning profile) change, and refreshes accounts about daily. GitHub is
  never the user's identity. See `ios/Shared/Accounts/README.md`.
- **Reading GitHub on the device (#103)** (`ios/Shared/Backfill/`, calls in
  `Backend/GitHubHistory.swift`): only a device that holds a GitHub token reads
  GitHub, for three things: `Baseline` (the 28 days before setup, for the goal
  step only, never stored), `GapFill` (holes older than the Worker's 7-day log,
  noticed by the log's `asOf` and added through `Arrival`) and `RepoList` (the
  synced `RepoCatalog`, written only when every linked account could be read).
  An expired token stops them quietly. The app's entry points are on `Backfill`.
  See `ios/Shared/Backfill/README.md`.
- **Notification permission** is asked only for a choice that notifies (#120):
  `ios/Shipped/Services/Notifications.swift` is the one place that reads it,
  asks for it and tells the Worker this device's push mode. Unlock never needs
  it: commits arrive as silent `content-available: 1` pushes, which need no
  permission, and connecting GitHub never asks for it. When iOS has notifications off, only that device goes quiet:
  the synced choice stays, and Notifications says so. The trial reminder is
  a local notification, scheduled only once notifications are allowed; after
  the paywall, it asks only when the choice is Never and iOS hasn't been
  asked, through the service (#52, #287, #313). Onboarding's step 11 asks
  through it too, and a decline there keeps the picked choice (#313). See `ios/Shipped/Features/Notifications/README.md`.

## Conventions

- TypeScript: strict; Zod validates every external input (GitHub webhook body, HTTP
  request bodies). Never trust unvalidated JSON.
- Swift: iOS 18 minimum, SwiftUI for all UI, `Codable` models in the Shared module.
  No force-unwraps in production code paths.
- UI: screens draw only with the design system (colours, type and radii from
  SharedKit's `ios/Shared/DesignSystem/`, spacing, motion and shared parts from
  `ios/Shipped/DesignSystem/`); never a hex value, font size or button of their own.
  See `ios/Shipped/DesignSystem/README.md`.
- Tests: Vitest for worker, XCTest for iOS. Every new pure function ships with unit
  tests; every external-facing handler ships with at least a happy-path and an
  error-path test.

## Personal setup only

On Isaac's Mac this project uses only his personal Claude setup, `~/.claude-personal`.
If a session finds it has loaded settings from `~/.claude`, a work email, or work
plugins or connectors, it stops at once, acts on nothing, and tells Isaac. Commits are
authored as `rmsy@me.com`.

## Way of working

Work is tracked as GitHub issues on the
[Shipped project board](https://github.com/users/rmsy/projects/4). Each session works
one issue, as "ticket 12". Any issue whose blockers are all closed can be worked.

**The ticket is the plan.** Each issue lists the requirements it covers, its
acceptance criteria, the files it owns and what it must not touch. Implement straight
from it. Stop and ask only if the ticket is ambiguous, contradicts the requirements,
or you believe it is wrong. An older issue with no "Owns" list is not a plan yet: plan
it in plan mode, naming the files it will touch, and make no edits until Isaac
approves.

For every ticket, in order:

1. **Read it**: `gh issue view <n>`. If any issue under "Blocked by" is still open,
   stop and say which. Open the design boards it links (see "Design").
2. **Set up**: `pnpm issue:start <n>` to mark the issue In Progress on the board. In a
   new worktree the `SessionStart` hook has already installed the dependencies and
   generated the Xcode project (see Worktrees); if it reported a failed step, run that
   step by hand first. Then check that no other ticket in flight owns the same files
   (see "Chain tickets that share files").
3. **Implement** only inside the ticket's "Owns" paths. Tests ship with the change,
   and so do the docs that describe it, wherever they live (see "Stay inside Owns"
   below).
4. **Verify**:
   - JS/TS: `pnpm format:check`, `pnpm lint`, `pnpm typecheck`, `pnpm test`.
   - Swift: `pnpm ios:test`, which builds the app and runs the SharedKit and app
     unit tests on this worktree's simulator, and `pnpm ios:uitest` when the
     change has UI or UI tests.
   - Anything visible: run the app in this worktree's simulator and look at it.
   - Accessibility: a pull request that adds or changes a screen passes the
     accessibility audit for its scenes before it is marked ready. The audit isn't
     part of the pull request's checks: run it on your branch, naming the scenes
     your change adds or touches (their `SceneRegistry` names), and mark the pull
     request ready only once its `ios (audit)` job passes. From a cloud session:
     ```bash
     gh api -X POST repos/rmsy/shipped/actions/workflows/ci.yml/dispatches \
       -f ref=<branch> -f 'inputs[scenes]=today share'
     gh api 'repos/rmsy/shipped/actions/workflows/ci.yml/runs?event=workflow_dispatch&branch=<branch>&per_page=1'
     ```
     The run also shows in the pull request's checks. On a Mac,
     `TEST_RUNNER_AUDIT_SCENES="today share" bundle exec fastlane audit` does the
     same. The pull request's description says how each screen reads with VoiceOver
     and that it was looked at at the largest text size. A new exemption needs a
     reason and an issue (see "Accessibility audit" in `ios/README.md`).
   - If a change depends on real Screen Time shielding and couldn't be checked on a
     device, say so in the pull request.
5. **Simplify**: run `/simplify` on the diff, then verify again. Skip it for a tiny
   change (see "How much review" below).
6. **Review**: run `/code-review` on the diff at the level "How much review" gives.
   Sort each finding into one of three:
   - a real defect in your change: fix it, then verify again;
   - a real defect you cannot fix here (in code outside your "Owns" paths, or too
     large): it becomes a follow-up issue in step 8;
   - uncertain, or you believe it is wrong: do not act on it and do not file it. List
     it in the pull request description with one line on why, for Isaac to rule on.

7. **Commit and rebase**: commit, `git fetch --prune origin`, `git rebase origin/main`,
   then verify again. If new commits came in, run `pnpm install` first, and
   `xcodegen` from `/ios` if they touched `ios/project.yml` or added or removed Swift
   files. If a conflict's resolution is not obvious, `git rebase --abort` and stop.
8. **File follow-ups**: anything you found and did not fix gets its own issue
   (`gh issue list --search` first, then `gh issue create`). A `TODO` comment or a
   line in the summary is not enough.
9. **Open the pull request**: push the branch and `gh pr create` with `Fixes #<n>` in
   the description. The description says what `/code-review` found and what you did
   about each finding: fixed, filed as an issue (with its number), or left for Isaac
   to rule on.
10. **Get CI green**: `gh pr checks --watch`. If a check fails, read its log, fix the
    cause, verify locally, push, and watch again. Repeat until every check passes.
    Never weaken or skip a test to get there. If a failure is not caused by your
    change, or you cannot fix it inside your "Owns" paths, stop and say so: that pull
    request is not ready for review.
11. **Answer comments**: if a review comment arrives, fix what it asks or reply saying
    why not, then verify, push, and get CI green again.
12. **Notify Isaac**: only once every check has passed, send one notification with the
    PushNotification tool, for example "Ticket 12: PR #57 is green and ready for
    review". Then stop, apart from step 13. Isaac reviews and merges. If you stopped
    early at any step, notify him of that instead, leading with what is blocking.
13. **Keep it free of conflicts until it merges**, without being asked. When main
    moves, the Conflicts workflow (`scripts/flag-conflicts.sh`) labels each pull
    request that can no longer be rebased onto main `merge conflict` and comments
    on it once per head commit. On that comment, or whenever you see your pull
    request can't be rebased, rebase onto `origin/main`, resolve, verify, push with
    `--force-with-lease` and get CI green again; the label comes off by itself. If a
    resolution is not obvious, `git rebase --abort` and say so. Never merge main into
    the branch, whatever a tool's default says. Rebase only for a real conflict
    (`gh api repos/rmsy/shipped/pulls/<n> --jq '.mergeable, .rebaseable'` shows a
    `false`): a branch that is merely behind main is fine, because Isaac merges with
    "Rebase and merge", which rebases it then.

### How much review

Match `/simplify` and `/code-review` to the change, and say in the pull request which
level you chose and why.

- **Tiny changes** (comments, docs or other changes with no logic, under about 20
  lines): skip `/simplify`, and run `/code-review low` or skip it.
- **Normal tickets**: run `/simplify`, then `/code-review medium`.
- **Risky areas**: `/code-review high`. In Shipped these are:
  - Screen Time shielding and unshielding: the `ShieldAction`, `ShieldConfig` and
    `DeviceActivityMonitor` extensions, the daily reset, and anything that decides
    whether the goal is met;
  - the webhook to push path: webhook signature checks, the event descriptor, APNs
    sending, and how the device applies a descriptor or reconciles counts;
  - auth and device registration: GitHub OAuth, tokens, App Check and the
    installation checks on `/device/register`;
  - the production database's schema and migrations;
  - signing, entitlements and the release configuration in `ios/project.yml`;
  - payments and in-app purchases: `Services/Subscriptions.swift` and
    `Features/Paywall/`.
- **Docs**: a substantive doc change gets at least `/code-review medium`. Only a
  minimal doc edit gets `low`.

In your final message, list the pull request, what the code review found, the
follow-up issues you filed (or say there were none), and anything Isaac needs to do by
hand.

### Worktrees

Each ticket gets its own worktree, so several tickets can be in progress at once and
an open pull request doesn't block the next one. The primary checkout stays on
`main`. Isaac dispatches each ticket from there with `claude agents`.

- Name the worktree after the issue, as in `fix/23-sign-out-unshield`. Claude creates
  it under `.claude/worktrees/` and copies in the gitignored files listed in
  `.worktreeinclude`. If the branch comes out as `worktree-fix+23-…`, rename it to
  `fix/23-…` before the first commit.
- The `SessionStart` hook (`.claude/hooks/worktree-bootstrap.sh`) runs `pnpm install`,
  `bundle install` and `xcodegen` the first time a session starts in a new worktree,
  and gives back the simulators of worktrees that are gone. The first Xcode build
  there is a full build.
- **Build folders**: Xcode keeps about 4 GB in DerivedData for each checkout and leaves
  it there when the checkout is deleted. The same hook, at every session start, deletes
  in the background the ones whose Shipped checkout is gone
  (`.claude/hooks/prune-build-folders.sh`; `--dry-run` lists them), so remove a
  worktree or `/tmp` checkout when you finish with it.
- **Simulators** come from a pool, `Shipped-sim-1`, `Shipped-sim-2` and so on, that
  every checkout shares, one checkout at a time. Claude Desktop asks Isaac before
  Claude first drives a simulator and remembers his answer by its UDID, so a reused
  simulator never asks again. `scripts/ios-sim.sh` prints the UDID of this
  checkout's simulator (`--name` prints its name), taking a free one or adding one to
  the pool. Ask it each time rather than reusing an old answer: a simulator left
  shut down and unasked for two hours can go to another checkout. Use that
  simulator for `simctl` install, launch, push and screenshot, and name it when you
  use Claude's simulator tools, never the one that happens to be booted: other
  sessions are using theirs at the same time. It may still have another checkout's
  build installed, so install yours first. Never delete or recreate a pool
  simulator, which would bring the prompt back; `scripts/ios-sim.sh --release`
  gives yours back early.
- **simslim** keeps those simulators light enough to run several at once. When it is
  installed (`brew install mobai-app/tap/simslim`), `scripts/ios-sim.sh` slims each
  simulator it adds with the profile in `ios/simslim.json`, which keeps Screen Time
  (`family`), push (`com.apple.apsd`) and StoreKit (`com.apple.storekitd`, for the
  paywall's UI tests) running. A pool simulator slimmed before StoreKit was kept
  needs `simslim on <udid> --preserve-boot-state --profile ios/simslim.json` again
  (or, while booted, `simslim enable <udid> com.apple.storekitd`). CI's iOS jobs
  make and slim theirs
  the same way. If a test needs a service the profile turns off, `simslim enable
<udid> <category>` turns it back on for that boot; add it to the profile only if
  every ticket needs it. If simslim still can't fit the simulators Isaac needs, the
  next thing to try is attrapp (github.com/everlof/attrapp).
- **Shared, so one session at a time**: the Simulator app's window (clicking through
  UI) and Isaac's phone. Screen Time shielding only works on a real device. Ask Isaac
  before using either.

### In a cloud session

A session running in the cloud reaches GitHub only through
`gh api repos/rmsy/shipped/...`. `gh issue`, `gh pr` and `gh project` do not work
there.

- Read the issue and open the pull request with the REST equivalents.
- Skip `pnpm issue:start`: the board cannot be reached. Say so in the pull request
  description.
- For "Chain tickets that share files", compare with every open pull request only,
  since the board's In Progress column cannot be read. Say in the pull request that
  the board was not checked.
- Subscribe to your pull request (`subscribe_pr_activity`) as soon as it is open, and
  stay subscribed until it merges. Its checks, review comments and the Conflicts
  workflow's comment reach you only that way; use it instead of
  `gh pr checks --watch`. A session on a Mac is not woken by that comment: the
  `merge conflict` label is how Isaac sees which pull requests need a rebase.
- If PushNotification is not available, the notification is the reply in the
  session's thread.
- The cloud runs Linux, so there is no Xcode, `xcodegen` or simulator. CI's iOS job is
  the only build and test of Swift changes there: say in the pull request that the
  app was not run.

### Rules that keep parallel agents apart

Several agents work at the same time, each in its own worktree.

- **Stay inside "Owns".** If the ticket cannot be done without editing a file outside
  it, stop and say so.
  - **Except docs that describe your change.** A Markdown doc, README or line of this
    file that your change makes out of date, or that should mention what your change
    adds, is updated in the same pull request, wherever it lives, without asking. It
    does not include code or its comments. Do not file a follow-up for such a doc.
  - **iOS docs live in the folder they describe.** A feature, Shared module or
    extension is documented in a `README.md` in its own folder (create it if there
    is none), not in `ios/README.md`, which keeps only app-wide setup, tests and
    conventions and a list of links. A new folder README adds one line to that list.
- **Do not edit any `package.json`, the lockfile, the Gemfile, `ios/project.yml` or
  CI** unless the ticket owns them. If a dependency, target or build setting is
  missing, stop and say so.
- **Nothing private goes in the repo**: no API keys, `.sentryclirc`, APNs keys,
  signing certificates or profiles (those live in `rmsy/shipped-certificates`,
  through `match`), and no path to a real user's home folder. Write such a path as
  `/Users/YOUR_USER`; CI checks for it.
- **Chain tickets that share files.** After `pnpm issue:start` and before you edit,
  compare your ticket's "Owns" with the "Owns" of every other issue In Progress and
  the files of every open pull request. If they overlap, mark your issue blocked by
  the other issue (see "Allowed"; for a pull request, the issue it fixes) and stop.
  When two tickets started together find each other, the higher-numbered one yields.
  If the overlapping pull request fixes no issue (a Dependabot bump, say), stop and
  say so. Adding a line to a shared list, such as the scene registry, the widget
  bundle, a route mount or the list of READMEs in `ios/README.md`, is not an
  overlap.
- **The contract is frozen** once #86 has merged: `ios/Shared/Models/` and
  `contract/`. If the contract is missing something your ticket needs, stop and raise
  it; do not change it in your pull request.
- **Stubs name their ticket.** Wave 0 leaves stubs whose "not implemented" error names
  the ticket that replaces them. Replace your own ticket's stubs; leave the others.
  - Each ticket's stubs are tested in their own file,
    `ios/SharedKitTests/Contract/Stubs/Stubs<n>Tests.swift`. Delete yours when you
    replace your stubs.
  - If you change a stub's signature, update every caller on `main` in the same pull
    request, even outside your "Owns". Then rebase onto `main` just before it merges,
    to catch callers added since, and fix those too.

### UI copy

Say only what will happen or what the user can do, in as few words as possible. Never
explain how the system works or why.

Every string is a placeholder until Isaac approves it (#129), including the copy on the
design boards and in tickets. List each new or changed user-facing string in the pull
request description.

### Commits

Subject in the imperative, no prefix, saying what changed. Body in plain prose saying
why, wrapped at about 72 columns. Reference the issue with `Refs #<n>` (the pull
request carries `Fixes #<n>`).

### Hooks

`.claude/settings.json` formats each file you edit and lints worker code, and when
you stop it typechecks and runs the worker tests if worker TypeScript changed. Swift
isn't checked by a hook (an Xcode build takes minutes): run `pnpm ios:test`. The
hooks act on the worktree you are editing, not the main checkout. If a hook reports a
failure, fix it; do not work around it.

### CI

`scripts/ci-changes.sh` decides from the changed paths which CI jobs a pull request
needs, so a docs-only change doesn't wait on a macOS runner. A change that adds a path
the script doesn't know runs everything. When you add a kind of file, update the
script and `scripts/ci-changes.test.sh` in the same pull request.

A second workflow, Conflicts (`.github/workflows/conflicts.yml`), checks every open
pull request each time main moves and flags the conflicted ones (see step 13 of the
ticket steps). It skips Dependabot's, which rebase themselves.

A third, Collisions (`.github/workflows/collisions.yml`), runs after it and compares the open pull requests with each other (`scripts/report-collisions.sh`).
It rewrites the issue labelled `collisions`: the pairs that would conflict today, and each file by how many pairs have collided in it in 14 days.
A file where three pairs have collided gets an issue labelled `hot file`, to split it or to chain the tickets that change it, unless one pull request is in every pair.
Closing that issue as not planned says the file is shared on purpose, and it isn't filed again.
The workflow comments on no pull request and blocks nothing.
Before you give Isaac pull requests to merge together, read that issue: merging one of a pair makes the other need a rebase.

## Remote and mutating actions

Never run anything that changes state outside your worktree, except what is listed
under "Allowed". That includes:

- pushing to `main`, plain `--force` pushing, or merging a pull request
- `pnpm --filter worker deploy:prod` / `wrangler deploy`, and staging's
  `pnpm --filter worker deploy:staging` / `wrangler deploy --env staging`
- `pnpm --filter worker db:migrate:prod` or any other write to the production
  database, and staging's `pnpm --filter worker db:migrate:staging`
- creating, changing or deleting Cloudflare resources (`wrangler d1`, `secret put`,
  routes, domains), in either environment: `wrangler secret put --env staging`
  too
- `fastlane beta`, or anything else that uploads to App Store Connect
- `fastlane setup` / `regen_profiles`, which create certificates and profiles in the
  Apple Developer portal and the signing repo
- changing the GitHub App, its webhook or its permissions
- any write to the project board other than `pnpm issue:start`
- closing, relabelling or editing issues, other than creating follow-ups and marking
  blockers as "Allowed" says

Allowed:

- Pushing your feature branch and opening or updating its pull request. After a rebase
  of an already-pushed branch, `git push --force-with-lease origin <branch>` (never
  plain `--force`).
- `gh issue create` for follow-ups.
- `pnpm issue:start <n>` for the issue you are working on.
- Marking your own issue, or a follow-up you filed, as blocked by another issue:
  ```bash
  id=$(gh api repos/rmsy/shipped/issues/<blocker> --jq .id)
  gh api -X POST repos/rmsy/shipped/issues/<n>/dependencies/blocked_by -F issue_id="$id"
  ```

When one of the forbidden actions is needed, stop and give Isaac the exact command or
step.

`.claude/settings.json` enforces the Cloudflare part with `permissions.deny` rules.
They hold in every session on a checkout that has them, Remote Control included:

- Any Bash command whose text has `wrangler` followed by a write verb (`deploy`,
  `delete`, `put`, `create`, `update`, `apply`, `execute`, `rollback`, `upload` and the
  rest), including through `npx`, `pnpm exec`, a path or `sh -c`, and `dev --remote`.
- The worker scripts that wrap them (`deploy:prod`, `db:migrate:prod`, and their
  staging and remote names), and any `api.cloudflare.com` call.
- On an MCP server whose name contains cloudflare, Cloudflare or CloudFlare, the
  tools that write: names with a write verb (create, delete, update, edit, deploy,
  upload, write and the rest), the per-endpoint `post_`, `put_` and `patch_` tools, and `d1_database_query`, which
  runs any SQL. The API server's `execute` runs any API call, so it asks Isaac each
  time.

Read-only wrangler commands (`whoami`, `tail`, `deployments list`, `d1 list`,
`d1 migrations list`, `versions list`, `secret list`, `kv key get` and so on), the
MCP servers' list, get, search, docs and observability tools, and `db:migrate:local`
still run. The rules read only the command text: a script file that calls wrangler gets
past them, so they back up the rule above rather than replace it. They also refuse a
commit message or `gh api` body that names one of those commands: write it to a file
and pass the file (`git commit -F`, `-F body=@file`). Never change these rules to get
a command through; give Isaac the command.

## Footguns (things we've actually hit)

- **`ios/project.yml` is the source of truth for the Xcode project.** Never
  hand-edit `ios/Shipped.xcodeproj/project.pbxproj` — it's gitignored and blown
  away by every `xcodegen` run. SPM packages, target dependencies, and
  build-phase scripts all go in `project.yml`. Third-party installers (Sentry
  wizard, etc.) patch the pbxproj by default — port their changes into
  `project.yml` and re-run `xcodegen`.
- **Swift packages are pinned to exact versions** in `project.yml` (#64), because
  `Package.resolved` lives in the gitignored, generated project. Bump one on
  purpose, in its own change; Dependabot can't.
- **Sentry is linked + initialised in the main `Shipped` app only.** The
  `ShieldAction`, `ShieldConfig`, and `DeviceActivityMonitor` extensions run
  under a ~6 MB memory cap, and sentry-cocoa's minimum footprint is ≥1 MB
  ([#4756](https://github.com/getsentry/sentry-cocoa/issues/4756) — users have
  reported OOM crashes in `DeviceActivityMonitor` specifically). Linking
  without calling `SentrySDK.start` in each extension is pure bloat; adding
  `start` calls risks OOM on the hot unlock path. Don't add Sentry to
  extensions without a concrete debugging need and a plan for the memory
  cost.
- **Sentry records no request URL** (#390): `sentryOptions()` in
  `ios/Shipped/AppDelegate.swift` turns off network breadcrumbs, `http.client`
  spans and failed-request events, because our paths carry push tokens, user
  IDs and repo names. Sentry may record crashes, app hangs, the errors and
  messages we capture, and traces without network spans; never request
  headers, bodies or IP addresses.
- **Report an error with `captureError(_:while:)`** (#414), in
  `ios/Shipped/AppDelegate.swift`, never `SentrySDK.capture(error:)`, which
  sends everything the error holds: failing URLs, file paths, repo names. Ours
  sends the domain, the code and a fixed description. Keep URLs, tokens and
  repo names out of `SentrySDK.capture(message:)` too.
