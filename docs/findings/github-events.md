# What the GitHub App's webhooks carry

Findings for [#84](https://github.com/rmsy/shipped/issues/84), from real deliveries
to the Shipped GitHub App and, for the events that weren't recorded, GitHub's
published examples. The fixtures, redacted, are in
[`contract/fixtures/github/`](../../contract/fixtures/github/). The Worker tickets
that act on them are #89 (accounts and installations), #91 (pushes) and #92 (access
ending).

Status, December 16, 2026: real deliveries of `installation` (`deleted`, then
`created`) and of a squash merge (its `pull_request`, its `push` to the default
branch and the `push` that deleted its branch) are written up below. Isaac
decided the same day not to wait for real deliveries of
`installation_repositories`, `github_app_authorization` and `member_removed`:
they are documented events, so their fixtures are GitHub's published examples.
The OAuth callback was not checked (see the last question).

## The App, as the installation reports it

The `installation` object in both deliveries lists what the installation was
granted:

- **Permissions**: `contents`, `issues`, `metadata` and `pull_requests`, all
  `read`.
- **Events**: `issues`, `member`, `organization`, `pull_request` and `push`.

Three things #84 asked for are not in either list, although Isaac confirmed on
December 16, 2026 that all three are on in the App's settings:

- **Email addresses** (an account permission) and **Members** (an organization
  permission) do not appear under `permissions`. So this personal account's
  installation lists only its repository permissions, and the Worker can't learn from
  an `installation` delivery whether these were granted. #89 finds out when it
  calls `GET /user/emails` with the user's token.
- **Installation target** does not appear under `events`.

One thing was there that #84 did not ask for: the **Issues** permission and
event. v1 counts commits only, so Isaac is removing both (December 16, 2026).
Later deliveries should no longer list them.

## Installation created and deleted

- **Reinstalling gives a new installation ID.** The account uninstalled the App
  (`deleted`, an installation created in April 2026) and installed it again
  (`created`, a new ID). Nothing in `created` names the old installation. So
  the Worker must key installations by ID, remove an installation's rows on
  `deleted` and never assume an account keeps its installation ID. #89 stores
  installations and #92 acts on `deleted` (see "Lost access" in
  `worker/README.md`).
- **The account is a numeric ID.** `installation.account.id`,
  `installation.target_id` and `sender.id` are the user's numeric ID, the key the
  contract uses for accounts. `account.login` is the current username. Neither
  delivery carries an email.
- **Both carry every repo the installation can reach.** With "All repositories"
  selected, `repositories` listed every repo the account owns, over a hundred,
  private ones included, by name and with `private: true`. The `deleted` delivery
  sends the full list too. v1 doesn't need the list, and the Worker should neither
  store it nor log the body: it names private repos.
- **`requester` is only in `created`**, and was `null` there.
- **Times carry an offset, not `Z`.** `created_at` and `updated_at` read like
  `2026-12-16T09:31:25.000-06:00`, and the offset follows daylight saving
  (`-05:00` for the April date). Parse them with the offset. They are the
  installation's own times, not the delivery's.
- **Headers.** `X-GitHub-Event: installation`. `X-GitHub-Hook-Installation-Target-Type`
  is `integration` and `X-GitHub-Hook-Installation-Target-ID` is the App's ID, the
  same for both deliveries. Both `X-Hub-Signature` (SHA-1) and
  `X-Hub-Signature-256` are sent; the Worker checks only the SHA-256 one.

## A squash merge

A pull request of 5 commits, merged with "Squash and merge" into the default
branch, which deleted its branch. GitHub sent three deliveries. Going by their
delivery IDs, which are time-based (version 1) UUIDs, they were made in this
order:

1. `pull_request`, `closed` and merged;
2. about 0.5 s later, the `push` of the squash commit to the default branch;
3. about 2 s after the first, the `push` that deleted the branch.

### `pull_request`, `closed`

- **`merged` is `true`**, and `merged_at` equals `closed_at`.
- **`merge_commit_sha` is the squash commit** on the default branch. Checked
  through the API: that commit has one parent and is none of the pull request's
  own commits.
- **`commits` is 5**, the pull request's commit count: the squash's weight.
- **`user` is the pull request's author**, who gets the credit. `merged_by` is who
  merged it; here they were the same account, so this delivery can't show which
  of the two GitHub makes the squash commit's author.
- **Nothing names the merge method.** A rebase merge also gives `merged: true`
  and a `merge_commit_sha` (its last rebased commit), and so does a merge commit
  (the merge commit itself). The Worker tells them apart by the push to the
  default branch, whose `commits` lists every commit between `before` and
  `after`:
  - **squash**: one commit, `merge_commit_sha`, `distinct: true`. This is what
    was recorded;
  - **rebase**: the rebased copies, `merge_commit_sha` last, all `distinct: true`;
  - **merge commit**: the pull request's own commits, already pushed and so
    `distinct: false`, then the merge commit.

  So a squash is a push whose only commit is `merge_commit_sha`. Only the squash
  case was recorded; the other two are GitHub's documented push behaviour.

- **`base.repo` carries the repo's merge settings**: here
  `squash_merge_commit_message: "COMMIT_MESSAGES"` and
  `squash_merge_commit_title: "COMMIT_OR_PR_TITLE"`. With `COMMIT_MESSAGES` the
  squash commit's message lists every squashed commit's message, `Co-Authored-By`
  lines included (see the push below). A repo set to the pull request's body or a
  blank message would leave out those entries. Whether GitHub still adds its own
  `Co-authored-by` lines then is not checked, so co-author matching on squash
  commits may depend on this setting.
- `installation` is just `id` and `node_id`.

### `push` of the squash commit to the default branch

- **One commit**: `ref` is the default branch, `after` and the commit's `id` are
  `merge_commit_sha`, `distinct` is `true`, and `created`, `deleted` and `forced`
  are `false`.
- **Nothing in the push names the pull request.** The only trace is the title's
  `(#12)` suffix, which comes from the repo's squash title setting
  (`COMMIT_OR_PR_TITLE`) and can be edited at merge time. So the Worker pairs the
  push with the `pull_request` delivery by `merge_commit_sha`, never by parsing
  the title.
- **The commit's author is the pull request's author** (also the merger here), with
  their GitHub login in `author.username`. The committer is GitHub (`web-flow`).
- **The message keeps every squashed commit's message**, each as a `* ` entry with
  its own `Co-Authored-By` lines, because the repo's setting is `COMMIT_MESSAGES`.
  GitHub then adds `---------` and one `Co-authored-by` line per co-author, once
  each: five commits naming the same co-author gave one line. Reading the
  trailers anywhere in the message finds them either way.
- **The commit's `timestamp` carries an offset**
  (`2026-12-16T12:48:32-06:00`); `repository.pushed_at` is the same moment in Unix
  seconds. The contract counts by when GitHub received the push, which here is
  that time.

### `push` that deleted the branch

- **`deleted` is `true`**, `after` is forty zeros, `commits` is empty and
  `head_commit` is `null`. Nothing to count: the Worker ignores it.
- **A push carries emails.** `pusher` is `{name, email}`, and
  `repository.owner` has `name` and `email` too. The Worker must not log or keep a
  push body.
- **Times differ by event.** In a push, `repository.created_at` and `pushed_at` are
  Unix seconds; in a `pull_request`, the same fields are ISO 8601 strings.

## The ticket's questions

### Does a squash merge's push carry enough to find its pull request?

No (see "A squash merge"). The push carries the squash commit, its author and
its co-authors, but nothing that reliably names the pull request or its commit
count. The Worker pairs it with the `pull_request` delivery, whose
`merge_commit_sha` is the squash commit's ID and whose `commits` is its weight.

Here the `pull_request` delivery was made about half a second before the push.
GitHub doesn't promise an order, and a failed delivery can be retried much later,
so the Worker handles both:

- **`pull_request` first** (as recorded): it keeps the merged pull request's
  `merge_commit_sha`, `commits` and author for a while. When a push to the
  default branch brings that commit as its only commit, the commit is a squash
  and gets that weight and credit.
- **`push` first**: the commit counts with weight 1, and the Worker notes that
  the push brought it alone. When the `pull_request` delivery arrives, it raises
  the weight only for a commit noted that way, as the contract's "A weight can
  rise" allows. A rebase or merge commit's push brought more than one commit, so
  its `merge_commit_sha` never gets the pull request's weight.

### Which event says a user left an org or lost access to a repo?

Five events, each sent only to an installation of the App. #92 handles them
(see "Lost access" in `worker/README.md`).

- **The user removes the App**: `installation` `deleted` (a real delivery),
  carrying the installation ID and the account's numeric ID. Enough to drop the
  installation and stop counting the account's repos through it (security
  condition 3).
- **A repo is taken out of the App's reach**: `installation_repositories`
  `removed`, with the installation and `repositories_removed` (`id`, `full_name`,
  `private`). Only possible with "Only select repositories".
- **The user revokes the App's sign-in** without uninstalling it:
  `github_app_authorization` `revoked`. It carries only `action` and `sender`, the
  user: no installation. The Worker finds the account by `sender.id`.
- **Someone leaves or is removed from an org**: `organization` `member_removed`,
  with `membership.user` (who left), `organization` and `installation`. Sent to
  the App's installation on that org, and needs the Members permission.
- **A collaborator is removed from a repo**: `member` `removed`, with `member`
  (who was removed), `repository` and `installation`. Sent to the App's
  installation on the account that owns the repo.

What the App doesn't hear about:

- **Anything where it isn't installed.** If a user loses access to an org or a
  repo whose owner never installed Shipped, no event comes. Pushes there don't
  reach the Worker either: an installation covers only repos its account owns.
- **Access that changes through teams.** Being removed from a team, or a team
  losing a repo, sends `membership` or `team` events, which the App doesn't
  subscribe to. The org's `member_removed` only covers leaving the org itself.
- **Visibility changes** (a public repo made private) send `repository` events,
  also not subscribed.

The examples for `member` `removed` and `organization` `member_removed` are
derived: GitHub's example set has none, so they are the published "added"
examples with `action` changed, which GitHub's schema gives the same fields.

### With OAuth during installation on, what does the callback carry?

Not checked. It isn't a webhook: it needs the callback URL GitHub redirects to
after an install, and an install attempt while the App is already installed. The
`created` delivery shows nothing about it (`requester` is `null`). Follow-up:
[#249](https://github.com/rmsy/shipped/issues/249).
