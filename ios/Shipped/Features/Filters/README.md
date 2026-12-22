# What counts

Paths are from `ios/`.

What counts (#119) opens from Settings, from the "What counts" boards. It
sets which commits count toward the goal: which repos, on which branches, and
whether co-authored ones do. Counting itself (`Shared/Counting/`) applies
those rules; these screens only change the synced settings, and nothing here
is sent to the server. All copy is a placeholder until Isaac approves it
(#129).

- **What counts** (`WhatCountsScreen`): today's progress (left out on a day
  off), the Repos and Branches rows, and the co-authored switch under
  Advanced.
- **Repos** (`CountsReposPage`): the orgs and accounts in the synced list
  with how many of their repos count, and when the list was last read.
- **One org** (`CountsOwnerPage`): a switch for all of it, then one per repo.
  Beside a repo is what it shipped today by the branch and co-author rules,
  also while it is off.
- **Branches** (`CountsBranchesPage`): the rule, and the repos with their
  own. "Add a repo" picks one (`CountsRepoPicker`) and opens its page
  (`CountsRepoRulePage`), which can give the rule back.

The pages share one frame, `CountsPage`. They are pushed inside this feature,
so only the first has a `Route`.

## Switches

A repo's own switch wins over its org's, and a repo without one follows its
org (`Filters.includes`). `CountsChange` keeps to that:

- An org's switch takes its repos with it: their own switches go, so they
  follow the org, and so do repos added later. Any of them can then be turned
  back.
- A repo turned back to what its org does loses its own switch and follows
  the org again.

A setting taken away stays in the settings with no value and the time it was
taken away, so it reaches the user's other devices.

## Saving, and asking first

Every change saves as it is made (`CountsEditor`, through
`model.changeSettings`), which counts today again and decides the lock. A
change that would lock apps that are open now waits for an answer in
`CountsLockSheet` first. `CountsDrop` decides that by asking the lock's own
decision before and after the change (`SettingsLockCheck.outcome`), so there
is no question while apps are locked, during an emergency pass or on a day
off. While the sheet is up the switch shows as moved; cancelling, or swiping
the sheet away, puts it back and changes nothing.

With every listed repo off, Repos says nothing counts, and the sheet says no
commit adds to the goal until a repo counts again.

## Updating the list

`RepoListUpdate` reads the list again when What counts opens
(`Backfill.refreshRepoList`), quietly. A device with no GitHub token for a
linked account can't, so in place of "Choose what Shipped can see on GitHub"
it offers "Reauthorize GitHub". That signs in to each such account in turn
(`GitHubConnect.reauthorize`, or the whole connect step when the App is
installed nowhere), then reads the list. Cancelling stops there and changes
nothing. A failure reads as it does in GitHub accounts
(`AccountsText.notice`).

## Trying it

The scenes are `whatCounts`, `whatCountsRepos`, `whatCountsReposOld` (a
device that can't update the list), `whatCountsOrg`, `whatCountsLock`,
`whatCountsBranches`, `whatCountsPickRepo` and `whatCountsRepoRule`. On the
fixture `whatCountsMet` the goal is just met, so turning off a repo that
shipped today asks first. On fixtures GitHub is faked (`FakeRepoListService`,
`FakeGitHubAccounts`).

Tests: `ShippedTests/Filters/` (each change, when it asks, the lists, saving
and reauthorizing) and `ShippedUITests/Filters/` (the walks through the
pages).
