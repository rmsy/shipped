# What the GitHub App's webhooks carry

Findings for [#84](https://github.com/rmsy/shipped/issues/84), from real deliveries
to the Shipped GitHub App. The deliveries themselves, redacted, are in
[`contract/fixtures/github/`](../../contract/fixtures/github/). The Worker tickets
that act on them are #89 (accounts and installations), #91 (pushes) and #92 (access
ending).

Status, December 16, 2026: the `installation` deliveries (`deleted`, then
`created`) are recorded and written up below. The squash merge's `push` and
`pull_request`, `installation_repositories`, `github_app_authorization` and
`member_removed` deliveries are still to record, so two of the ticket's three
questions are still open.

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
  `deleted` and never assume an account keeps its installation ID. Today's Worker
  does none of this: #89 stores installations and #92 acts on `deleted`.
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

## The ticket's questions

### Does a squash merge's push carry enough to find its pull request?

Not answered yet. It needs a squash merge of a pull request with two or more
commits: its `push` and its `pull_request` (`closed`, merged), and the order they
arrive in.

### Which event says a user left an org or lost access to a repo?

Partly answered.

- **The user removes the App**: `installation` with `action: "deleted"`, carrying
  the installation ID and the account's numeric ID. That is enough for the Worker to
  drop the installation and stop counting the account's repos through it
  (security condition 3). Nothing handles it yet; #92 adds that.
- Still to record: `installation_repositories` (a repo taken out of the App's
  reach), `github_app_authorization` `revoked` (the user revokes the App's sign-in
  without uninstalling it), and `member` or `organization` `member_removed`
  (someone loses access to a repo or leaves an org). What the App doesn't hear
  about is answered once those are in.

### With OAuth during installation on, what does the callback carry?

Not answered yet. The `created` delivery shows nothing about it (`requester` is
`null`). It needs the callback URL GitHub redirects to after an install, and an
install attempt while the App is already installed.
