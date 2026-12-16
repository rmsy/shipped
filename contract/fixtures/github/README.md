# GitHub's deliveries

Real webhook deliveries to the Shipped GitHub App, recorded for
[#84](https://github.com/rmsy/shipped/issues/84). They are GitHub's format, not
ours: no contract test decodes them. The Worker's webhook tests (#91, #92) use
them as request bodies. What they show is written up in
[`docs/findings/github-events.md`](../../../docs/findings/github-events.md).

One folder per `X-GitHub-Event`, one file per `action`. Each file is the request
body as delivered, with these changes:

- The account, its login, user ID and node ID are made up (`octo-shipper`, 5550001),
  and so is every URL built from them.
- Installation IDs, the App's ID and its client ID are made up.
- The `repositories` list is cut to three made-up repos. The real list named every
  repo the account owns, private ones included. Its shape (`id`, `node_id`, `name`,
  `full_name`, `private`) is kept.
- Everything else is as GitHub sent it, key order and timestamps included.

The bodies no longer match the signatures GitHub sent, so the signature headers are
not kept. A test signs a body itself, with its own secret.

## Recorded

| File                        | `X-GitHub-Event` | Recorded          | What happened                                                                       |
| --------------------------- | ---------------- | ----------------- | ----------------------------------------------------------------------------------- |
| `installation/deleted.json` | `installation`   | December 16, 2026 | The account uninstalled the App                                                     |
| `installation/created.json` | `installation`   | December 16, 2026 | The account installed it again, for all repositories, and got a new installation ID |

Both came with these headers (values made up where noted):

| Header                                   | Value                                                       |
| ---------------------------------------- | ----------------------------------------------------------- |
| `Content-Type`                           | `application/json`                                          |
| `User-Agent`                             | `GitHub-Hookshot/<build>`                                   |
| `X-GitHub-Event`                         | `installation`                                              |
| `X-GitHub-Delivery`                      | a UUID, different for each delivery                         |
| `X-GitHub-Hook-ID`                       | the App's webhook ID, the same for both                     |
| `X-GitHub-Hook-Installation-Target-Type` | `integration`                                               |
| `X-GitHub-Hook-Installation-Target-ID`   | the App's ID (made up here as 900001, the bodies' `app_id`) |
| `X-Hub-Signature`                        | `sha1=` HMAC of the body                                    |
| `X-Hub-Signature-256`                    | `sha256=` HMAC of the body                                  |

## Still to record

#84 asks for one real delivery of each of these. Each goes in its own folder here,
redacted the same way.

| Event                                         | How to make one                                                         |
| --------------------------------------------- | ----------------------------------------------------------------------- |
| `push` of a squash merge with several commits | Merge a pull request of two or more commits with "Squash and merge"     |
| `pull_request`, `closed` and merged by squash | The same merge                                                          |
| `push` of an ordinary commit                  | Push one commit to any branch                                           |
| `installation_repositories`                   | Change which repos the App can reach (needs "Only select repositories") |
| `github_app_authorization`, `revoked`         | Revoke the App's authorization in GitHub's settings                     |
| `member` or `organization` `member_removed`   | Remove someone from a repo or an org where the App is installed         |
