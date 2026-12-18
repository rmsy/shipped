# Backfill

Paths are from `ios/`.

`Shared/Backfill/` reads from GitHub with this device's GitHub token (#103), for
three things the Worker can't give: the user's last 28 days for the goal step,
holes in history older than the Worker's 7-day log, and the list of orgs and repos
for the filter screens. The REST calls are in `Shared/Backend/GitHubHistory.swift`.

Only a device that holds a token does any of this: it gets one by connecting or
reauthorizing (see [Accounts](../Accounts/README.md)). An expired or revoked token
stops all three quietly; nothing is shown and nothing locks. Only the app runs
them, never an extension.

## The baseline (`Baseline`)

Right after connecting, the goal step (#110) asks for the commits per day over the
28 days before today, to show behind its slider. It counts each commit once, on
the day it was committed by the user's day end and time zone, among the commits on
the default branches of the repos the App reaches that a linked account with a
token here authored. It reads at most the 30 most recently pushed repos, 6 at a
time, and gives up after 5 seconds (`Baseline.timeLimit`), or as soon as GitHub
refuses: the goal step works without it.

The baseline is a value for that step only. Nothing is written to the store, so
streaks and history still count from install.

## Gap filling (`GapFill`)

A phone that doesn't hear from the Worker for more than a week (off, or offline)
can't get what the Worker's log has dropped. Gap filling notices the hole by the
log's `asOf` (`DeviceMarkers.logAsOf`): when the newest `asOf`, less 7 days, is
later than the `asOf` it saw last, nothing written in between can come from the
log any more. It keeps the hole, with an hour's margin on each side, in
`BackfillState` until it is filled.

It then reads, for each linked account with a token here, the commits that account
authored on the default branch of each repo the App reaches that was pushed to
since the hole began, and adds the ones the device doesn't have through `Arrival`,
the same add-only path as a push. A commit from before its account was linked is
left out, as the Worker leaves it out; one that arrived after the hole is left to
the log. Each commit carries its account as its author and an empty co-author
list, weight 1, and the first line of its message.

- **Which time.** A commit is filed at GitHub's push time where GitHub gives one,
  and at its commit time otherwise. The push time comes from the repo's activity
  (`GET /repos/{owner}/{repo}/activity`, on the default branch), which names only
  the last commit of each push or merge; every other commit gets its committer
  date. The two differ when a commit was made, or rebased, long before it was
  pushed: then it is filed on the day it was committed, where the Worker would
  have filed it on the day it was pushed. If the activity can't be read, every
  commit gets its commit time.
- **Co-authored commits are not recovered.** GitHub lists a repo's commits by
  author, not by `Co-authored-by` line, so finding the commits an account only
  co-authored would mean reading every commit of every repo in the hole. Those
  stay missing.
- **Squash merges** count with weight 1: the pull request's commit count isn't
  read.
- **A day that already closed keeps its close.** A day closed as missed stays
  missed; gap filling completes history, it doesn't rewrite outcomes. A day not
  closed yet is closed by the lock as usual, counting what was added.
- **Bounded.** One run makes at most 100 requests. A run cut short (out of
  requests, offline, a token that stopped, a "rate limited" answer) keeps the hole
  and the repos already read (`Gap.done`), and the next run goes on from the next
  repo. Running it again once a hole is filled asks GitHub nothing. A hole older
  than 400 days is dropped unread.

## The repo list (`RepoList`)

The orgs and repos the App reaches for every linked account (`GET
/user/installations` and each installation's repositories), written to the synced
`RepoCatalog` with the time it was read, so every device shows the same list. It
is read when the filter screens open (`Backfill.refreshRepoList()`, #119) and about
daily (`RepoList.interval`, 20 hours). It is written only when this device holds a
working token for every linked account, so reading one account never drops
another's repos. A device that can't changes nothing and answers `cannotUpdate`
with the accounts it lacks (`Backfill.repoListNeedsToken()` says the same without
reading), so the Repos screen can offer "Reauthorize GitHub". A list another device
read later is kept.

## Rate limits

Every request counts against its run's `RequestBudget` (Baseline 60, GapFill 100,
RepoList 50). A "rate limited" answer (403 or 429 with no requests remaining or a
`Retry-After`) stops the run; gap filling and the repo list then wait until the
time GitHub gave (`BackfillState.rateLimitedUntil`). Nothing is shown to the user.

## The app's way in (`Backfill`)

`Backfill` runs these with this device's tokens (`GitHubAccess`, renewed through
the Worker client the app set at launch, `Ingest.client`) and keeps `BackfillState`
in the app's `UserDefaults` (`backfill.state`); it never syncs.

- `Backfill.runDaily()`: the repo list if it's due, then gap filling. Quiet, and
  one at a time. Nothing calls it yet: #394 wires it up.
- `Backfill.refreshRepoList()`: for the filter screens as they open.
- `Backfill.baseline()`: for the goal step.

## Tests

`SharedKitTests/Backfill/` covers each over a fake GitHub that answers by path:
the baseline from fixture answers, a slow GitHub and no commits at all; gap filling
once and running it twice, push times, a closed missed day, a rate limit, a run cut
short, an expired and a revoked token; the repo list's daily read, a device without
a token and a rate limit; and what each GitHub answer means.
