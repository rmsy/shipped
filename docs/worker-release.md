# Worker release strategy

A proposal for [#367](https://github.com/rmsy/shipped/issues/367): how a merge to
`main` reaches the production Worker without a hand-run deploy, and how every app
version already on people's phones keeps working through each release.

**Decision:** adopted as recommended by Isaac on December 18, 2026, every open
choice below at its recommended answer. The same day he asked for the support
window to be automated, both rules (section 3). The version header and the
minimum version are the contract changes this adoption approves. The work is
filed as #374 to #380 (see the end).

## The recommendation

Every merge that changes the Worker deploys itself, from a GitHub Actions workflow
that only a push to `main` can start. It tests the Worker, deploys to staging, checks
staging, then deploys to production and checks production. A release with no
migration goes all the way without anyone. A release with a migration stops before
production's migration and waits for Isaac to approve it in GitHub, one tap. If a
check after the production deploy fails, the workflow rolls the Worker back to the
version before.

Compatibility rests on three rules and two checks. Migrations only ever add, so the
old code runs on the new schema. The Worker is released before any app that needs
it. Nothing an app version reads is removed while that version is still supported.
CI fails a pull request that breaks the contract of a released app version, and a
pull request whose migration breaks the Worker on `main`.

Two things have to be in the first App Store build, because they can't be added to
it later: the app tells the Worker its version on every call, and a minimum version,
raised automatically by the Worker, can put an "Update Shipped" screen in front of
an app that is too old.

The v1 release (#133) stays hand-run by Isaac. Staging deploys from the workflow
as soon as #137 has set it up; production follows after #133 is verified.

## Open choices for Isaac

In the order they matter:

1. **Production gate.** Recommended: automatic for releases without a migration,
   Isaac's approval for a release with one. Or: Isaac approves every production
   deploy. Or: fully automatic, migrations included.
2. **Who applies migrations.** Recommended: the workflow, after Isaac's approval.
   Or: Isaac by hand, as now, with the workflow waiting until the schema is there.
3. **Version header and minimum version in v1.** Recommended: yes, both, before the
   first App Store build. A contract change, so it needs Isaac's yes (the contract
   is frozen).
4. **Support window.** The Worker serves every app version at or above a minimum
   version. A version drops below the minimum once it hasn't called in 30 days, or
   was released more than 12 months ago. Isaac, December 18, 2026: both are
   automated (section 3). Still open: the guards in section 3.
5. **A webhook that arrives late counts on the day it was pushed.** Recommended:
   yes, by reading the push's `repository.pushed_at` (a counting change, its own
   ticket). Or: keep counting it on the day it arrives.
6. **Automatic redelivery of failed webhooks.** Recommended: not now. Isaac
   redelivers by hand after an incident. Doing it automatically puts the GitHub
   App's private key in GitHub Actions.
7. **v1.** Recommended: #133 stays hand-run, staging deploys from the workflow
   from the start, and production joins after #133 is verified.

## What is true today

- The Worker is deployed by hand: Isaac runs `pnpm --filter worker db:migrate:prod`
  and `pnpm --filter worker deploy:prod` (`worker/package.json`).
- There was one environment, `shipped` on workers.dev. #137 added staging,
  `shipped-staging`, which Debug builds of the app are to use
  (`ios/Shared/Backend/Environment.swift`).
- The app does not tell the Worker its version yet.
  The Worker reads and answers the two headers of section 3 (#375), and #376 makes the app send and read them.
  The `/oauth` calls send
  `User-Agent: Shipped/0.1 (iOS)`, a fixed string (`ios/Shared/TokenManager.swift`).
  The other calls send URLSession's default User-Agent, which names the build
  number, but nothing in the contract promises that.
- The push payload and the log answer carry `v: 1`. An app that doesn't know a
  push's `v` decodes nothing and catches up from the log; an app that doesn't know
  the log's `v` can't catch up at all (`ios/Shared/Models/Wire/WireTypes.swift`).
- An error body with a `code` the app doesn't know reads as `internal`
  (`ios/Shared/Backend/Log.swift`).
- The Worker writes the 7-day log before it answers a webhook. A failure is a 500
  that GitHub records as a failed delivery (`worker/README.md`, "Counting").
  `receivedAt` is the time the delivery reached the Worker (`worker/src/github.ts`).
- The Worker had no health route; #374 added `GET /health` and the smoke script.
  Workers Logs is not turned on in `worker/wrangler.toml`. Errors are
  `console.error` lines, read with `wrangler tail`.
- The repo is public, so GitHub environments with required reviewers and
  environment secrets are available on GitHub's free plan
  ([Managing environments][gh-envs]).

## 1. Trigger and path

**Recommended.** A new workflow, `.github/workflows/worker-deploy.yml`, started by
a push to `main` whose changes touch what the deployed Worker is made of:
`worker/src/`, `worker/src-public/`, `worker/scripts/` (which builds the landing
page), `worker/migrations/`, `worker/wrangler.toml`, `worker/package.json`,
`contract/releases.json` (the release dates of section 3) and the lockfile.
A change to tests or docs alone deploys
nothing. Its jobs, in order:

1. **Test.** Install, typecheck, lint, the Worker's tests and the compatibility
   checks (section 4). It runs its own tests rather than waiting for CI, because
   CI on `main` also waits for the macOS jobs, which can queue for 20 minutes, and
   because CI cancels a run on `main` when the next merge lands (`concurrency` in
   `ci.yml`). A deploy must never be cancelled halfway.
2. **Staging.** In the GitHub environment `staging`: apply staging's pending
   migrations, deploy, and run the staging check (section 2).
3. **Production migration**, only when production has a pending migration
   (`wrangler d1 migrations list --remote` is read-only). In the GitHub environment
   `production-migrate`, which has Isaac as required reviewer: record the D1 Time
   Travel bookmark, then apply the migrations.
4. **Production.** In the GitHub environment `production`: note the version now
   deployed, deploy, run the production check, and roll back to the noted version
   if it fails.

The workflow has its own `concurrency` group with `cancel-in-progress: false`, so
two merges deploy one after the other and never at once. GitHub keeps one waiting
run and drops older waiting ones, which is fine: the newest `main` holds every
change.

The workflow deploys through the Worker's own package scripts (`deploy:prod` and
#137's `deploy:staging`), not a bare `wrangler deploy`: their `predeploy` step
builds the landing page into `worker/public/`, which is gitignored, so a fresh
checkout has none. They run wrangler from the lockfile, not a wrangler the action
downloads, so CI deploys with the version the tests ran with.

**Only the newest `main` deploys.** A re-run of a `push` run deploys that run's
commit, not the newest one, so re-running an old failed run would put an older
Worker back. Each deploy job first checks that its commit is still the head of
`main`, and stops if it isn't.

**Alternatives.**

- _Isaac approves every production deploy._ Safest, but every Worker merge then
  needs a second tap, and a forgotten approval leaves production behind `main`,
  which breaks the "Worker before app" order (section 8).
- _Fully automatic, migrations included._ Fastest. A migration is the one step a
  rollback can't undo, so the gate sits there.
- _Gradual deployments_ (a new version takes a share of requests, then all of them,
  [Gradual deployments][cf-gradual]). Not now. The Worker's traffic is a few
  webhooks and app calls a minute, so 10% of it proves nothing in minutes, and a
  device would hear from two versions at once. Worth revisiting with many users.
- _Cloudflare's own Git builds_ (Workers Builds). It would deploy on merge, but
  it can't hold a migration for approval or run our checks in between, and it
  needs Cloudflare to have access to the repo.

**Cost.** One workflow file, three GitHub environments, two Cloudflare tokens and a
health route. Staging's own setup is #137.

## 2. The check between staging and production

**Recommended.** A script, `worker/scripts/smoke.ts`, that takes the Worker's
address and checks, in about ten seconds:

1. `GET /health` answers the version just deployed (from the version metadata
   binding, compared with the version ID wrangler printed) and the newest
   migration in the schema.
2. A call without App Check, such as `GET /log`, answers 401 with the contract's
   error body, `appCheckFailed`. This proves the router, the middleware and the
   error body all load.
3. **Staging only:** a signed `ping` webhook answers 200, and a signed push from
   the test repo's fixture answers 200. That is the webhook path against
   staging's database, up to matching the push to linked accounts: the
   fixture's account is made up, so nothing is written to the log. It needs
   staging's webhook secret as a GitHub secret too.

Production gets checks 1 and 2 only. Sending a made-up push to production would
write to real users' logs.

**Not proven by any of this**, and only provable on a phone: that Apple accepts the
push and a real device wakes, that App Check passes with a real App Attest token,
and that the lock lifts. Isaac's own phone is the canary. After a release, the
workflow's summary lists what to watch for an hour: `wrangler tail` for
`push failed` and `unhandled` lines, or Workers Logs once it is on.

**Later.** Turn on Workers Logs (`[observability]` in `wrangler.toml`) so error
rates per version can be read, and add an error-rate check to the production job.

## 3. App compatibility

**Who the Worker serves.** Every app version at or above a minimum version.
A TestFlight build counts as the version it carries, and only once that version is on the App Store.
A version drops below the minimum
once it hasn't called the Worker in 30 days, or was released more than 12 months
ago. Isaac asked on December 18, 2026 for both to be automatic, and both can be:

- **"Hasn't called in 30 days."** The Worker keeps one row per app version with
  the last day it was seen (from the version header below), written at most once
  a day per version. It is a count of versions, not of devices or people.
- **"Released more than 12 months ago."** The release step that copies the
  contract (section 4) also records the version's release date, and the deploy
  builds those dates into the Worker.
- **Raising it.** The Worker's daily job (the cron it already runs) sets the
  minimum to the oldest version still in use under both rules. It is kept in the
  database, never goes down, and each raise is logged. `/health` shows it.
- **Telling the app.** Every Worker answer carries it in a
  `Shipped-Minimum-Version` header, and the app keeps the last value it saw.
  Remote Config keeps a minimum too, as Isaac's manual override, and the app
  uses the higher of the two. Doing it in the Worker needs no new credentials:
  writing Remote Config from a scheduled job would need a Firebase service
  account key as a GitHub secret.

Guards, so a bug or a quiet week can't send everyone to "Update Shipped":

- The minimum never passes the newest version that has been on the App Store
  for 30 days, so a version that is 13 months old isn't retired the day after its
  replacement ships.
- The pre-header builds (the 0.1 app) aren't measured. They stop being served at
  the v1 release (#133) anyway.
- The minimum only makes removal allowed. Removing a field, route or payload `v`
  is still a pull request Isaac merges.

**How the Worker knows which app is calling.** It doesn't today. Recommended, and
it must be in the first App Store build:

- Every call to the Worker sends `Shipped-App-Version: <version> (<build>)`, for
  example `1.0 (42)`. The Worker treats a missing header as "before 1.0", so the
  0.1 app and old TestFlight builds still work.
- `POST /device/register` stores it on the device row, so the Worker knows which
  push payload `v` each device reads before it sends one (section 4).
- The Worker logs it beside each error (it is not personal data), so "who still
  calls this route" has an answer before anything is removed.

This is a contract change: two new headers, both optional, and a new optional
field on the device row. The contract is frozen, so it needs Isaac's yes and a ticket of its own.

**An app that is too old.** Recommended for v1: a full-screen "Update Shipped"
state with a button to the App Store, shown when the app's version is below the
minimum. The lock keeps working from what the app already has. The
Worker does not refuse old apps itself: a new error code would read as `internal`
on the very apps it is meant for. Copy is a placeholder until Isaac approves it.

**When something may be removed.** A field, enum value, route or payload `v` that a
supported app reads or sends stays until the minimum version is past every version
that uses it. Removal is its own release (see "two releases" in section 5).

**Alternatives.** Parse the default User-Agent instead of adding a header: it
names the build only, and Apple can change its form. No minimum version in v1: then
an app that is too old can never be told, because the screen would have to be in
that old app already.

## 4. Enforcing compatibility in CI

`contract/README.md` ("Changing a format") has the rules. Nothing checks them.
Recommended, two checks in the Worker's tests, which run in CI and in the deploy
workflow:

1. **Released contracts.** When an app version is released, its contract is
   copied to `contract/released/<version>/`: the fixtures, and a JSON Schema of
   each wire format generated from the Zod schemas (Zod 4 has
   `z.toJSONSchema`). The test, for every version still supported:
   - every request fixture of that version is accepted by today's Worker;
   - every response today's Worker builds, for the same fixtures, still has
     every field that version's schema requires, with the same type;
   - no enum that version reads has a value it didn't have (the rule an older
     reader breaks on, since it refuses the whole message);
   - every route that version calls still exists.

   A failure names the app version it would break.

2. **Old code on the new schema.** For a pull request that adds a migration: apply
   every migration, including the new one, then run `main`'s Worker tests against
   the result. This is the state between "migrate" and "deploy", and after any
   rollback (section 5). It fails a migration that drops or renames what `main`
   still uses.

**The other way, app against the deployed Worker.** With continuous deploy,
production is `main` within minutes of a merge, so an app built from `main` meets
the Worker it was tested with. What is left is the order rule (section 8): a pull
request that changes both sides lands the Worker first. The iOS tests already
decode the same fixtures.

**Cost.** A release step that copies the contract (a script, run when Isaac cuts an
App Store build), and two test files. The schema comparison is the larger piece.

## 5. Migrations

**The rule: migrations only add.** Between "migrate" and "deploy" the old Worker
serves on the new schema, and after a rollback it does again, for as long as it
takes. So every migration must work with the Worker already deployed: add tables,
add columns that are nullable or have a default, add indexes. Check 2 in section 4
enforces it.

**Changes that need two releases.** Renaming or dropping a column or table, adding
a `NOT NULL` without a default, changing what a column means:

1. First release: add the new shape, write both, read the new one.
2. Second release, after the first is out and no rollback target still reads the
   old shape: drop the old one. This migration always waits for Isaac (it does
   anyway, under the recommended gate).

**Who applies them.** Recommended: the workflow, in the `production-migrate` job,
after Isaac approves in GitHub. Staging's are applied without approval.
`wrangler d1 migrations apply` rolls back a migration that fails and keeps the ones
before it ([D1 commands][cf-d1-commands]).

**Backup and restore.** D1 Time Travel is always on: any minute of the last 30 days
on Workers Paid, 7 on Free ([Time Travel][cf-time-travel]). Before migrating, the
job writes the current bookmark into the run's summary, so going back is one
command for Isaac. A restore is destructive: it overwrites the database in place,
including everything written since (log rows, new registrations), though it can
itself be undone with the bookmark it returns. Log rows lost that way come back only
if their webhooks are redelivered (section 7). Which plan the account is on is
worth checking: 7 days is short over a holiday.

**Alternatives.** Isaac applies migrations by hand, as now: the workflow then checks
that production has no pending migration and stops if it has. Safe, but a migration
release waits for Isaac at a terminal instead of a tap.

**v1 is the exception.** `0002_v1.sql` drops the 0.1 `devices` rows, so it breaks
the "only add" rule on purpose. It is applied by hand in #133.

## 6. Rollback

**What Cloudflare offers.** `wrangler rollback` (or Deployments in the dashboard)
puts any of the last 100 versions back in seconds. It is refused when a D1 or KV
resource bound to the Worker was deleted or changed between the two versions
([Rollbacks][cf-rollbacks]). Every deploy, and every secret change, makes a new
version ([Versions and deployments][cf-versions]).

**Recommended.**

- **Automatic** when the production check fails right after a deploy: the job rolls
  back to the version it noted before deploying, and fails, so GitHub emails Isaac.
- **By hand** for anything found later: Isaac runs `wrangler rollback` (the run's
  summary prints the exact command and version), or reverts the merge on `main`,
  which deploys the revert. Agents never do either.
- **The schema stays.** Rollback changes code only. Because migrations only add,
  the old code runs on the new schema. A Time Travel restore is the last resort
  (section 5).

**Cost.** Nothing beyond the workflow. The token needs Workers Scripts Edit, which
deploy needs anyway.

## 7. Deliveries during a bad deploy

GitHub doesn't redeliver failed deliveries by itself. A delivery that got an error,
or no answer within 10 seconds, can be redelivered by hand from the App's Advanced
settings, or through the API, for 3 days ([Handling failed deliveries][gh-failed],
[Redelivering webhooks][gh-redeliver]).

The app's catch-up (#99) reads the Worker's 7-day log, and a failed delivery never
reached the log, so catch-up can't recover it. #103's gap fill only runs when a
device's newest record is older than the log reaches, so it doesn't cover a few
hours either. Commits from a failed delivery stay missing until it is redelivered.

**Recommended.**

- The runbook, after any incident: in the App's Advanced settings, redeliver every
  failed delivery since the bad deploy. A redelivery is harmless: the log keeps the
  earliest times and devices merge a commit they already have
  (`worker/README.md`, "Counting").
- **Count a late delivery on the day it was pushed.** Today `receivedAt` is when the
  delivery reached the Worker, so a push redelivered the next morning counts on the
  wrong day. A push delivery carries `repository.pushed_at`, which matched the push
  time in the delivery recorded for #84. Using it, within a sanity bound, fixes
  late and redelivered pushes alike. It changes counting, a risky area, so it is its
  own ticket and Isaac's call.
- **Not now:** GitHub's documented script that redelivers failed deliveries every
  6 hours ([Automatic redelivery][gh-auto-redeliver]). It needs the GitHub App's
  private key as a GitHub secret, a key the Worker itself was kept from holding.

## 8. Order with app releases

**The Worker ships first.** Anything a new app needs is in production before the
app reaches TestFlight. With continuous deploy that happens on merge; a pull request
that changes both sides is split, Worker first.

**A Worker change that would break today's apps** is held back by the version
header, not by a flag: the Worker keeps the old behaviour for devices whose stored
version is below the one that understands the new behaviour, for example a push
payload `v: 2` only to devices that registered with a version that reads it. Once
the minimum version passes that version, a later release removes the old path.

**Remote Config** (#122) stays for the app's own switches, such as the outage
banner. It isn't a good gate for Worker behaviour, because the Worker would have to
read it.

## 9. Secrets and permissions

**Cloudflare.** Two API tokens, one per environment, both created by Isaac:

- Custom tokens limited to the one account, with Workers Scripts Edit and D1 Edit
  ([API token permissions][cf-permissions]). D1 Edit is for migrations and the Time
  Travel bookmark. Cloudflare's guide starts from the "Edit Cloudflare Workers"
  template ([GitHub Actions][cf-gha]), which grants more than this needs.
- Account-wide permissions cover both Workers and both databases, so two tokens
  separate them only in GitHub, by environment. Separate Cloudflare accounts would
  separate them for real; not worth it now.
- With an expiry date Isaac sets, and a reminder to roll it.
- The custom domain (#42) adds Workers Routes Edit for the zone when it lands.

**GitHub.**

- Environment secrets, not repository secrets: `CLOUDFLARE_API_TOKEN` and
  `CLOUDFLARE_ACCOUNT_ID` in `staging`, `production-migrate` and `production`,
  and staging's webhook secret for its check. A job sees an environment's secrets
  only after the environment's rules pass ([Deployment environments][gh-env-concept]).
- Each environment allows deployments from `main` only. `production-migrate`
  requires Isaac's review.
- The workflow is started only by `push` to `main`. No `pull_request_target`, no
  `workflow_dispatch` for production. A pull request from a fork never gets
  secrets, the branch rule stops any other branch from reaching an
  environment, and a re-run of an old run stops at the head-of-`main` check
  (section 1).
- `permissions: contents: read`. Third-party actions pinned to a commit SHA.

**The Worker's own secrets** (`GITHUB_WEBHOOK_SECRET`, `GITHUB_CLIENT_SECRET`,
`APNS_AUTH_KEY_P8`, `EMAIL_HASH_KEY`) stay Isaac's to set with
`wrangler secret put`. The workflow never sets them. Before deploying, it compares
`wrangler secret list` (names only, read-only) with a committed list of the names
the code needs, and stops if one is missing, so a release that needs a new secret
waits for Isaac to set it.

**Agents.** Nothing here gives an agent a way to deploy: the workflow runs only on
Isaac's merge, with secrets agents can't read. What changes is that **a merge is now
a deploy**. CLAUDE.md gains, under "Remote and mutating actions": agents never
start, re-run, cancel or approve the deploy workflow, or change its environments
or secrets; and a pull request that changes the deployed Worker says at the top
"Merging deploys the Worker", and names any migration in it.

## 10. What changes for v1

- **#133 stays hand-run.** The first release is unlike the rest: `0002_v1.sql`
  drops the 0.1 rows, `EMAIL_HASH_KEY` may still need setting, and the 0.1 app on
  Isaac's phone stops working at that moment. Its runbook gains one line: after
  this release, production deploys from the workflow.
- **#137 gains:** the `staging` GitHub environment and its secrets in Isaac's
  steps; staging's webhook secret as a GitHub secret too, for the check; and the
  check script in place of "the end-to-end test pointed at staging".
- **Staging deploys from the workflow** as soon as #137's steps are done. The
  production jobs are switched on (one line in the workflow) after #133's three
  commits are recorded.

## Follow-up tickets

Filed December 18, 2026, in the order they can be done:

1. #374 `GET /health` and the smoke script (after #137).
2. #375 The Worker learns each app's version, raises the minimum automatically
   and sends it (after #374). Before the first App Store build.
3. #376 The app sends its version and shows "Update Shipped" below the minimum
   (after #375). Before the first App Store build.
4. #377 The released-contracts check, the old-code-on-new-schema check and the
   release step (after #375).
5. #378 The deploy workflow, its environments, CLAUDE.md's lines for agents, and
   the "Releasing" runbook with redelivery after an incident (after #137, #374 and
   #377). It also carries the changes to #133 and #137 from section 10.
6. #379 Count a late or redelivered push on the day it was pushed (after #310).
7. #380 Workers Logs, and a rollback when a deploy raises the error rate (after
   #378).

[cf-gradual]: https://developers.cloudflare.com/workers/versions-and-deployments/gradual-deployments/
[cf-rollbacks]: https://developers.cloudflare.com/workers/versions-and-deployments/rollbacks/
[cf-versions]: https://developers.cloudflare.com/workers/versions-and-deployments/
[cf-time-travel]: https://developers.cloudflare.com/d1/reference/time-travel/
[cf-d1-commands]: https://developers.cloudflare.com/workers/wrangler/commands/d1/
[cf-permissions]: https://developers.cloudflare.com/fundamentals/api/reference/permissions/
[cf-gha]: https://developers.cloudflare.com/workers/ci-cd/external-cicd/github-actions/
[gh-envs]: https://docs.github.com/actions/deployment/targeting-different-environments/using-environments-for-deployment
[gh-env-concept]: https://docs.github.com/en/actions/concepts/workflows-and-actions/deployment-environments
[gh-failed]: https://docs.github.com/en/webhooks/using-webhooks/handling-failed-webhook-deliveries
[gh-redeliver]: https://docs.github.com/en/webhooks/testing-and-troubleshooting-webhooks/redelivering-webhooks
[gh-auto-redeliver]: https://docs.github.com/en/webhooks/using-webhooks/automatically-redelivering-failed-deliveries-for-a-github-app-webhook
