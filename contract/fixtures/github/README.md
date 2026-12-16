# GitHub's deliveries

Webhook deliveries to the Shipped GitHub App, for
[#84](https://github.com/rmsy/shipped/issues/84): real ones where they were
recorded, and GitHub's published examples for the rest (see "From GitHub's
examples"). They are GitHub's format, not ours: no contract test decodes them. The
Worker's webhook tests (#91, #92) use them as request bodies. What they show is
written up in
[`docs/findings/github-events.md`](../../../docs/findings/github-events.md).

One folder per `X-GitHub-Event`, one file per delivery. Each recorded file is the request
body as delivered, with these changes:

- The account, its login, user ID and node ID are made up (`octo-shipper`, 5550001),
  and so is every URL built from them.
- Installation IDs, the App's ID and its client ID are made up. The recorded repo events carry
  installation 70000002, the one `installation/created.json` made.
- Repos are made up. The repo in `pull_request` and `push` is
  `octo-shipper/hello-world` (80000001), the first one in the installation's list.
- Commit SHAs, pull request IDs and numbers, branch names, names, emails, file
  paths, and the pull request's title and body are made up. A SHA and its short
  form in a URL are replaced together.
- The squash commit's message is made up but keeps the real one's shape: the title
  with `(#12)`, one `* ` entry per squashed commit with its own message and
  `Co-Authored-By` line, then `---------` and GitHub's `Co-authored-by` line.
- The `repositories` list is cut to three made-up repos. The real list named every
  repo the account owns, private ones included. Its shape (`id`, `node_id`, `name`,
  `full_name`, `private`) is kept.
- Everything else is as GitHub sent it, key order and timestamps included. That
  includes the repo's metadata (times, size, language), so the real deliveries
  can be traced to a public repo. Nothing in them is private.

The bodies no longer match the signatures GitHub sent, so the signature headers are
not kept. A test signs a body itself, with its own secret.

## Recorded

| File                                     | `X-GitHub-Event` | Recorded          | What happened                                                                       |
| ---------------------------------------- | ---------------- | ----------------- | ----------------------------------------------------------------------------------- |
| `installation/deleted.json`              | `installation`   | December 16, 2026 | The account uninstalled the App                                                     |
| `installation/created.json`              | `installation`   | December 16, 2026 | The account installed it again, for all repositories, and got a new installation ID |
| `pull_request/closed-squash-merged.json` | `pull_request`   | December 16, 2026 | A pull request of 5 commits was merged with "Squash and merge"                      |
| `push/squash-merged-to-main.json`        | `push`           | December 16, 2026 | The same merge's squash commit arriving on the default branch                       |
| `push/branch-deleted.json`               | `push`           | December 16, 2026 | GitHub deleted that pull request's branch after the merge                           |

All came with these headers (values made up where noted):

| Header                                   | Value                                                       |
| ---------------------------------------- | ----------------------------------------------------------- |
| `Content-Type`                           | `application/json`                                          |
| `User-Agent`                             | `GitHub-Hookshot/<build>`                                   |
| `X-GitHub-Event`                         | the folder's name                                           |
| `X-GitHub-Delivery`                      | a UUID, different for each delivery                         |
| `X-GitHub-Hook-ID`                       | the App's webhook ID, the same for all                      |
| `X-GitHub-Hook-Installation-Target-Type` | `integration`                                               |
| `X-GitHub-Hook-Installation-Target-ID`   | the App's ID (made up here as 900001, the bodies' `app_id`) |
| `X-Hub-Signature`                        | `sha1=` HMAC of the body                                    |
| `X-Hub-Signature-256`                    | `sha256=` HMAC of the body                                  |

## From GitHub's examples

Isaac decided on December 16, 2026 not to wait for real deliveries of these:
they are documented events. Each is an example from
[`@octokit/webhooks-examples`](https://www.npmjs.com/package/@octokit/webhooks-examples)
7.6.1, GitHub's published example set, with its accounts, repos and IDs changed to
the values above. Everything else is the example's own, so it can differ from a
real delivery: `installation_repositories/removed.json` gives the installation's
times as Unix seconds, where the real `installation` deliveries give strings with
an offset.

| File                                     | Example used                                                           | Who's who                                                                                                                       |
| ---------------------------------------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `installation_repositories/removed.json` | `installation_repositories` `removed`                                  | `octo-shipper` takes `dotfiles` out of installation 70000002                                                                    |
| `github_app_authorization/revoked.json`  | `github_app_authorization` `revoked`                                   | `octo-shipper` revokes the App's sign-in                                                                                        |
| `organization/member_removed.json`       | `organization` `member_added` (with an installation), `action` changed | `org-admin` (5550003) removes `octo-shipper` from `octo-org` (6660001); the App's installation on the org is 70000011           |
| `member/removed.json`                    | `member` `added` (with an installation), `action` changed              | `repo-owner` (5550002) removes `octo-shipper` from `repo-owner/shared-app` (80000010); the App's installation there is 70000010 |

The example set has no `member_removed` or `member` `removed`, so those two are
the "added" examples with `action` changed (and `changes` dropped). GitHub's
schema gives each pair the same fields. The membership's `state` is the example's
`pending`.
