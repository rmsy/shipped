---
name: ticket
description: Work one GitHub issue of this repo ("ticket 12") from reading it to a green pull request that stays free of conflicts. Use when asked to work, start, resume or finish a ticket or issue, or to open, fix or rebase its pull request.
argument-hint: <issue number>
---

# Work a ticket

**The ticket is the plan.**
Each issue lists the requirements it covers, its acceptance criteria, the files it owns and what it must not touch.
Implement straight from it.
Stop and ask only if the ticket is ambiguous, contradicts the requirements, or you believe it is wrong.
An older issue with no "Owns" list is not a plan yet: plan it in plan mode, naming the files it will touch, and make no edits until Isaac approves.

The rules in the root `CLAUDE.md` hold at every step, above all "Rules that keep parallel agents apart" and "Remote and mutating actions".

These steps are written for a cloud thread of the Claude project, where most tickets are worked.
It runs Linux, so there is no Xcode, `xcodegen` or simulator, and it reaches GitHub only through `gh api`, on this repo's paths (`repos/rmsy/shipped/...`) and the search paths: `gh issue`, `gh pr` and `gh project` do not work there.
A cloud thread can push only the branch it was given, so it works one ticket at a time and holds one open pull request: a second ticket at the same time needs a thread of its own.
In a worktree on Isaac's Mac, read "On Isaac's Mac" at the end before you start: it says which steps differ.

## The steps, in order

1. **Read it.**

   ```bash
   gh api repos/rmsy/shipped/issues/<n> --jq '.title, .body'
   gh api repos/rmsy/shipped/issues/<n>/dependencies/blocked_by --jq '.[] | select(.state == "open") | .number'
   ```

   If the second command prints an issue, or an issue the body lists under "Blocked by" is still open, the ticket is still blocked: stop and say by which.
   Open the design boards the ticket links (see "Design" in the root `CLAUDE.md`).

2. **Set up.**
   Run `pnpm install` if `node_modules` is missing: no hook installs the dependencies in the cloud.
   Then check that no open pull request changes the files your ticket owns (see "Chain tickets that share files" in the root `CLAUDE.md`):

   ```bash
   gh api 'repos/rmsy/shipped/pulls?state=open&per_page=100' --jq '.[] | "\(.number) \(.title)"'
   gh api 'repos/rmsy/shipped/pulls/<pr>/files?per_page=100' --jq '.[].filename'
   ```

3. **Implement** only inside the ticket's "Owns" paths.
   Tests ship with the change.
   Correct any doc your change made false, and add to a doc only what "Docs say what the code can't" allows.

4. **Verify.**
   - JS/TS: `pnpm format:check`, `pnpm lint`, `pnpm typecheck`, `pnpm test`.
     No hook formats your files in the cloud: run `pnpm exec prettier --write <files>` on the ones you changed.

   - Swift: CI's iOS job is the only build and test of a Swift change in the cloud.

   - Anything visible: a cloud thread cannot run the app.
     If you ran it on the Mac through Remote Control, say in the pull request what you ran and saw.
     Upload screenshots into the pull request itself, once it is open; never push them to a branch.
     The cloud's `gh` cannot upload, so the Remote Control session does it on the Mac (`gh` 2.99 or newer, run outside the sandbox, where it wrongly calls the login invalid):

     ```bash
     gh pr edit <pr> --attach 'today-dark.png#Today, goal met, dark mode'
     ```

     That adds the picture to the end of the description.
     `gh` does not rewrite a local path inside an `<img>` tag: for a table or a set width, attach first, then edit the description to use the URL it got.
     The repo is public: only fixture data may show.

   - Accessibility: a pull request that adds or changes a screen passes the accessibility audit for its scenes before it is marked ready.
     The audit isn't part of the pull request's checks.
     Run it on your branch, naming the scenes your change adds or touches by their `SceneRegistry` names:

     ```bash
     gh api -X POST repos/rmsy/shipped/actions/workflows/ci.yml/dispatches \
       -f ref=<branch> -f 'inputs[scenes]=today share'
     gh api 'repos/rmsy/shipped/actions/workflows/ci.yml/runs?event=workflow_dispatch&branch=<branch>&per_page=1'
     ```

     The run also shows in the pull request's checks.
     Mark the pull request ready only once its `ios (audit)` job passes.
     The pull request's description says how each screen reads with VoiceOver and that it was looked at at the largest text size.
     A new exemption needs a reason and an issue (see "Accessibility audit" in `ios/README.md`).

   - If a change depends on real Screen Time shielding and couldn't be checked on a device, say so in the pull request.

5. **Simplify.**
   Run `/simplify` on the diff, then verify again.
   Skip it for a tiny change (see "How much review").

6. **Review.**
   Run `/code-review` on the diff at the level "How much review" gives.
   The diff can be uncommitted, or already committed and reviewed as `origin/main...HEAD`.
   Sort each finding into one of three:
   - a real defect in your change: fix it, then verify again;

   - a real defect you cannot fix here (in code outside your "Owns" paths, or too large): it becomes a follow-up issue in step 8;

   - uncertain, or you believe it is wrong: do not act on it and do not file it.
     List it in the pull request description with one line on why, for Isaac to rule on.

7. **Commit and rebase.**
   Commit, `git fetch --prune origin`, `git rebase origin/main`, then verify again.
   If new commits came in, run `pnpm install` first.
   If a conflict's resolution is not obvious, `git rebase --abort` and stop.

8. **File follow-ups.**
   Anything you found and did not fix gets its own issue.
   Search first, then create it:

   ```bash
   gh api -X GET search/issues -f q='repo:rmsy/shipped is:issue <words>' --jq '.items[] | "\(.number) \(.state) \(.title)"'
   gh api -X POST repos/rmsy/shipped/issues -f title='<title>' -F body=@<file>
   ```

   A `TODO` comment or a line in the summary is not enough.

9. **Open the pull request.**
   Push the branch, then:

   ```bash
   gh api -X POST repos/rmsy/shipped/pulls -f title='<title>' -f head=<branch> -f base=main -F body=@<file>
   ```

   The description has `Fixes #<n>`.
   It says which review level you chose and why, what `/code-review` found, and what you did about each finding: fixed, filed as an issue (with its number), or left for Isaac to rule on.
   It lists each new or changed user-facing string (see "UI copy" in the root `CLAUDE.md`).
   A pull request from the cloud is read as: `pnpm issue:start` skipped, the board not checked, and the app not run.
   Its description says so only where one of those is not true.
   Subscribe to the pull request (`subscribe_pr_activity`) as soon as it is open, and stay subscribed until it merges.
   Its checks, review comments and the Conflicts workflow's comment reach you only that way.

10. **Get CI green.**
    If a check fails, read its log, fix the cause, verify locally, push, and wait for the checks again.
    Repeat until every check passes.
    Never weaken or skip a test to get there.
    If a failure is not caused by your change, or you cannot fix it inside your "Owns" paths, stop and say so: that pull request is not ready for review.

11. **Answer comments.**
    If a review comment arrives, fix what it asks or reply saying why not, then verify, push, and get CI green again.

12. **Tell Isaac**, only once every check has passed, in one message: for example "Ticket 12: PR #57 is green and ready for review".
    Send it with the PushNotification tool; if that is not available, the message is the reply in the thread.
    List the pull request, what the code review found, the follow-up issues you filed (or say there were none), and anything Isaac needs to do by hand.
    Then stop, apart from step 13.
    Isaac reviews and merges.
    If you stopped early at any step, tell him that instead, leading with what is blocking.

13. **Keep it free of conflicts until it merges**, without being asked.
    When main moves, the Conflicts workflow (`scripts/flag-conflicts.sh`) labels each pull request that can no longer be rebased onto main `merge conflict` and comments on it once per head commit.
    On that comment, or whenever you see your pull request can't be rebased, rebase onto `origin/main`, resolve, verify, push with `--force-with-lease` and get CI green again; the label comes off by itself.
    If a resolution is not obvious, `git rebase --abort` and say so.
    Never merge main into the branch, whatever a tool's default says.
    Rebase only for a real conflict (`gh api repos/rmsy/shipped/pulls/<n> --jq '.mergeable, .rebaseable'` shows a `false`).
    A branch that is merely behind main is fine, because Isaac merges with "Rebase and merge", which rebases it then.

## How much review

Match `/simplify` and `/code-review` to the change.
Where the ticket names a review level, use the ticket's.

- **Tiny changes** (comments, docs or other changes with no logic, under about 20 lines): skip `/simplify`, and run `/code-review low` or skip it.

- **Normal tickets**: run `/simplify`, then `/code-review medium`.

- **Risky areas**: `/code-review high`.
  In Shipped these are:
  - Screen Time shielding and unshielding: the `ShieldAction`, `ShieldConfig` and `DeviceActivityMonitor` extensions, the daily reset, and anything that decides whether the goal is met;

  - the webhook to push path: webhook signature checks, the event descriptor, APNs sending, and how the device applies a descriptor or reconciles counts;

  - auth and device registration: GitHub OAuth, tokens, App Check and the installation checks on `/device/register`;

  - the production database's schema and migrations;

  - signing, entitlements and the release configuration in `ios/project.yml`;

  - payments and in-app purchases: `Services/Subscriptions.swift` and `Features/Paywall/`.

- **Docs**: a substantive doc change gets at least `/code-review medium`.
  Only a minimal doc edit gets `low`.

## On Isaac's Mac

Each ticket gets its own worktree, so several tickets can be in progress at once and an open pull request doesn't block the next one.
The primary checkout stays on `main`.
Isaac dispatches each ticket from there with `claude agents`.

- **The worktree** is named after the issue, as in `fix/23-sign-out-unshield`.
  Claude creates it under `.claude/worktrees/` and copies in the gitignored files listed in `.worktreeinclude`.
  If the branch comes out as `worktree-fix+23-…`, rename it to `fix/23-…` before the first commit.

- **Build folders**: Xcode keeps about 4 GB in DerivedData for each checkout and leaves it there when the checkout is deleted.
  The `SessionStart` hook, at every session start, deletes in the background the ones whose Shipped checkout is gone (`.claude/hooks/prune-build-folders.sh`; `--dry-run` lists them), so remove a worktree or `/tmp` checkout when you finish with it.

- **Step 1**: `gh issue view <n>` works there, as do `gh pr` and `gh project`.

- **Step 2**: the `SessionStart` hook (`.claude/hooks/worktree-bootstrap.sh`) has already run `pnpm install`, `bundle install` and `xcodegen` in a new worktree; if it reported a failed step, run that step by hand first.
  Run `pnpm issue:start <n>` to mark the issue In Progress on the board.
  Then compare your ticket's "Owns" with the "Owns" of every other issue In Progress, as well as the files of every open pull request.

- **Step 4**: the hooks format and lint what you edit (see "Hooks" in the root `CLAUDE.md`).
  For Swift, run `pnpm ios:test`, and `pnpm ios:uitest` when the change has UI or UI tests.
  For anything visible, run the app in this worktree's simulator and look at it (see "Simulators" in `ios/README.md`).
  The audit runs there as `TEST_RUNNER_AUDIT_SCENES="today share" bundle exec fastlane audit`, from `/ios`.

- **Step 7**: after a rebase that brought in new commits, also run `xcodegen` from `/ios` if they touched `ios/project.yml` or added or removed Swift files.

- **Step 9**: `gh pr create`.
  The description is not read as a cloud one: say what you ran.

- **Step 10**: `gh pr checks --watch`.

- **Step 13**: a session on the Mac is not woken by the Conflicts workflow's comment.
  The `merge conflict` label is how Isaac sees which pull requests need a rebase.
