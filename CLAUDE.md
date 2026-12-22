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
  design.
  The code says how each part is built today, and a ticket that makes a line in a part's docs false corrects it (see "Docs say what the code can't").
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

## How the parts fit together

A part's note lives in a `CLAUDE.md` in its own folder: a screen in `ios/Shipped/Features/<Feature>/`, a shared module in `ios/Shared/<Module>/`, and so on.
A note holds the rules a session working there must not break, not a description of the part.
Claude Code loads a folder's note by itself when a session reads or edits a file there.
Before you change a folder, read its `CLAUDE.md` and `README.md`.
`git ls-files '*/CLAUDE.md'` lists every note.

These rules bind code outside the folder whose note explains them:

- Day arithmetic, and turning a day into a `Date` and back, go through `DayMath.swift` and `DayBoundary.swift`, never a `Calendar` (`ios/Shared/Counting/`).

- Read the shared store freely; change it only with `write` or `update`.
  Day records are add-only (`ios/Shared/Store/`).

- Every entry point that can change the lock calls `LockEnforcer.run` (`ios/Shared/Lock/`).

- Extensions read the store: they never touch CloudKit (`ios/Shared/Sync/`) or RevenueCat (`ios/Shipped/Features/Paywall/`).

- `ios/Shipped/Services/Notifications.swift` is the one place that reads or asks for notification permission (`ios/Shipped/Features/Notifications/`).

The notes below are the ones no single folder owns.
A ticket never describes its change here (see "Docs say what the code can't").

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
- Markdown: one sentence per line, with a blank line between list items.
  Never re-wrap lines you aren't changing.
  Git reads two edits to one wrapped paragraph, or to lines next to each other, as a conflict, even when they change different sentences.
  Older docs are still wrapped at a column: when you change a sentence there, put it on lines of its own and leave the lines around it as they are.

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
3. **Implement** only inside the ticket's "Owns" paths.
   Tests ship with the change.
   Correct any doc your change made false, and add to a doc only what "Docs say what the code can't" allows.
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
A pull request from the cloud is read as: `pnpm issue:start` skipped, the board not checked, and the app not run.
Its description says so only where one of those is not true.

- Read the issue and open the pull request with the REST equivalents.
- Run `pnpm install` first if `node_modules` is missing: no hook installs the dependencies there.
- Skip `pnpm issue:start`: the board cannot be reached.
- For "Chain tickets that share files", compare with every open pull request only, since the board's In Progress column cannot be read.
- Subscribe to your pull request (`subscribe_pr_activity`) as soon as it is open, and
  stay subscribed until it merges. Its checks, review comments and the Conflicts
  workflow's comment reach you only that way; use it instead of
  `gh pr checks --watch`. A session on a Mac is not woken by that comment: the
  `merge conflict` label is how Isaac sees which pull requests need a rebase.
- If PushNotification is not available, the notification is the reply in the
  session's thread.
- The cloud runs Linux, so there is no Xcode, `xcodegen` or simulator.
  CI's iOS job is the only build and test of Swift changes there.
  If you ran the app on the Mac through Remote Control, say in the pull request what you ran and saw.

### Rules that keep parallel agents apart

Several agents work at the same time, each in its own worktree.

- **Stay inside "Owns".** If the ticket cannot be done without editing a file outside
  it, stop and say so.
  - **Except docs.**
    A sentence in a README, a folder `CLAUDE.md` or any other Markdown doc that your change makes untrue is corrected or deleted in the same pull request, wherever it lives, without asking.
    So is a line that "Docs say what the code can't" allows: add it where it belongs.
    That does not include code or its comments.
    Do not file a follow-up for such a doc.
- **Docs say what the code can't.**
  A ticket does not describe its change in any doc: not in this file, not in a folder's `CLAUDE.md`, not in a README.
  The code, its tests and the pull request already say what was built.
  Add a line only for what a session would get wrong after reading the code: a decision and its reason, a rule that binds code elsewhere, a trap, a step someone must do by hand, or what a check on a device or the network found (`docs/findings`).
  Most pull requests add no doc line.
  - A folder's `CLAUDE.md` holds only the rules a session working there would otherwise break, a line or two each.
    A folder with no such rule has none.
  - A folder's `README.md` holds that folder's decisions, reasons and traps, not a walk through its code.
    Create one only when you have such a line to write.
    Nothing lists these files, so a new one adds no line anywhere else.
  - `ios/README.md` keeps only app-wide setup, tests and conventions.
  - This file changes only to correct a line your change made false, or when your ticket owns it.
  - Older docs say more than this.
    Leave them as they are: correct or delete only the sentence your change made false.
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
  bundle or a route mount, is not an overlap.
- **No file that every ticket adds to.**
  Two pull requests that add a line at the same place conflict, however small the lines.
  So a ticket keeps its notes, lists and registrations in its own feature's folder, and never creates a file or list that later tickets must each add to.
  Where a list has to gather the features, it has one line per feature, in alphabetical order.
  If your ticket can only be done by adding to a file that other tickets also add to, do it, name the file in the pull request and file an issue to split it.
  Still shared until #470 splits them: the scene registry, the fixtures, Today's card sources and the audit exemptions.
- **The contract is frozen** once #86 has merged: `ios/Shared/Models/` and
  `contract/`. If the contract is missing something your ticket needs, stop and raise
  it; do not change it in your pull request.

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

On Isaac's Mac, Remote Control included, `.claude/settings.json` formats each file you edit and lints worker code, and when you stop it typechecks and runs the worker tests if worker TypeScript changed.
A cloud thread of the Claude project runs none of these hooks: format the files you changed (`pnpm exec prettier --write <files>`) and run step 4's checks yourself.
Swift isn't checked by a hook (an Xcode build takes minutes): run `pnpm ios:test`. The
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
- `wrangler dev --remote`, and a Cloudflare MCP server's `d1_database_query`, which runs any SQL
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

On Isaac's Mac, Remote Control included, `.claude/settings.json` enforces the Cloudflare part with `permissions.deny` rules.
A cloud thread of the Claude project does not apply them (checked December 22, 2026).
There, only this section and the missing Cloudflare credentials stand in the way.

The rules refuse any Bash command whose text has `wrangler` followed by a write verb, `wrangler dev --remote`, the worker scripts that wrap those (`deploy:prod`, `db:migrate:prod`, and their staging and remote names), and any `api.cloudflare.com` call.
On a Cloudflare MCP server they refuse the tools that write and `d1_database_query`, which runs any SQL, and the API server's `execute` asks Isaac each time.
Read-only wrangler commands, the MCP servers' read tools and `db:migrate:local` still run.
The rules read only the command text: a script file that calls wrangler gets past them, so they back up the rule above rather than replace it.
They also refuse a commit message or `gh api` body that names one of those commands: write it to a file and pass the file (`git commit -F`, `-F body=@file`).
Never change these rules to get a command through; give Isaac the command.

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
