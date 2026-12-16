# Shipped Worker

Near-stateless Cloudflare Worker that receives GitHub webhooks and fans them
out to iOS devices as silent APNs pushes. The device applies each event
atomically to local state and (un)shields apps. The Worker keeps **one** D1
table: `devices(apns_token, installation_id, github_login, ...)`.

## Endpoints

| Method | Path                  | Description                                                                                                                |
| ------ | --------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| POST   | `/device/register`    | Upsert `(token, installation_id)` rows for the installations the caller's GitHub user token can access; `403` if none are. |
| DELETE | `/device/:apns_token` | Idempotent unregister. Returns 204.                                                                                        |
| POST   | `/github/webhook`     | HMAC-verified webhook. Acks fast, fans out pushes via `waitUntil`.                                                         |

Handled events: `push`, `pull_request` (action=`closed`), `issues` (action=`closed`).
Everything else is silently ignored. A push goes to the devices of its commit
authors; a closed PR or issue goes only to the devices of whoever closed it.

## The GitHub App

The Worker's webhook is the Shipped GitHub App's (`shipped-earn-your-scroll`). Only
Isaac changes the App's settings. This is the App as its installation reported it
on December 16, 2026 (#84); what each delivery carries is in
[`docs/findings/github-events.md`](../docs/findings/github-events.md), and real
deliveries are in [`contract/fixtures/github/`](../contract/fixtures/github/).

| Permission                | Access    | Why                                                                                      |
| ------------------------- | --------- | ---------------------------------------------------------------------------------------- |
| Contents                  | Read-only | To be sent `push` events and read a repo's commits                                       |
| Metadata                  | Read-only | Required by GitHub for every App                                                         |
| Pull requests             | Read-only | Squash credit: to be sent `pull_request` events and read a merged PR's commits           |
| Issues                    | Read-only | Not needed by v1, which counts commits only. Left over from 0.1                          |
| Email addresses (account) | Read-only | To match co-authors to linked accounts by verified email. Not in the installation's list |
| Members (organization)    | Read-only | To learn when someone leaves an org. Not in the installation's list                      |

| Event                       | Why                                                                      |
| --------------------------- | ------------------------------------------------------------------------ |
| `push`                      | The commits that count                                                   |
| `pull_request`              | A squash merge's author and commit count (`closed` and merged)           |
| `member`                    | A collaborator removed from a repo loses access                          |
| `organization`              | `member_removed`: someone leaves an org                                  |
| `issues`                    | Not needed by v1. Left over from 0.1                                     |
| `installation`              | Always sent. `created` and `deleted`: an account adds or removes the App |
| `installation_repositories` | Always sent. Repos added to or removed from the App's reach              |
| `github_app_authorization`  | Always sent. `revoked`: the user revokes the App's sign-in               |

#84 also asked for the Installation target event, which is not in the
installation's list either.

## Schema & migrations

Schema lives in `migrations/` (Cloudflare's D1 migrations convention — one numbered
`.sql` file per change). Tests apply them automatically via `readD1Migrations` +
`applyD1Migrations` in `vitest.config.ts` and `test/apply-migrations.ts`. There is
no separate `schema.sql` — the migrations dir is the single source of truth for
DDL, both for tests and for `wrangler d1 migrations apply`.

To add a new migration:

```bash
pnpm --filter worker exec wrangler d1 migrations create shipped-devices <name>
```

## Local dev quickstart

```bash
pnpm install
pnpm --filter worker db:migrate:local       # wrangler d1 migrations apply (local)
pnpm --filter worker dev                     # wrangler dev
```

### Configuration

Non-secret config (`APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_BUNDLE_ID`, `APNS_HOST`)
lives in `wrangler.toml` under `[vars]` and is committed. Edit it directly.

Only true secrets go through `wrangler secret put`:

```bash
pnpm --filter worker exec wrangler secret put GITHUB_WEBHOOK_SECRET
pnpm --filter worker exec wrangler secret put APNS_AUTH_KEY_P8   # paste the full .p8 PEM, BEGIN/END lines included
```

For development against the sandbox APNs endpoint, change `APNS_HOST` in
`wrangler.toml` to `https://api.sandbox.push.apple.com` (or add a `[env.dev]`
override when we start using wrangler environments).

### Create the real D1 database

The `wrangler.toml` ships with a placeholder `database_id`. Create a real D1
and paste the returned id into `wrangler.toml`:

```bash
pnpm --filter worker exec wrangler d1 create shipped-devices
```

Then apply migrations against the remote DB:

```bash
pnpm --filter worker db:migrate:prod
```

### Tail logs

```bash
pnpm --filter worker exec wrangler tail
```

## Scripts

| Script             | What it does                          |
| ------------------ | ------------------------------------- |
| `pnpm dev`         | `wrangler dev` (local Miniflare loop) |
| `pnpm deploy:prod` | `wrangler deploy` to production       |
| `pnpm test`        | Vitest (Workers pool) with coverage   |
| `pnpm lint`        | `eslint .` (root config)              |
| `pnpm typecheck`   | `tsc --noEmit`                        |

> Note: `pnpm test` boots a local Miniflare/workerd process which binds to
> `127.0.0.1`. Run from a shell that can open loopback ports (most sandboxed
> CI runners are fine; locked-down sandboxes are not).

## Silent push payload

```json
{
  "aps": { "content-available": 1 },
  "ev": {
    "id": "<X-GitHub-Delivery UUID>",
    "kind": "push | pr_closed | issue_closed",
    "org": "acme",
    "repo": "acme/shipped",
    "actor": "sender-login",
    "author": "commit-or-pr-author-login",
    "merged": true,
    "delta": 1,
    "at": "2026-04-17T18:42:00Z"
  }
}
```

Transport headers: `apns-push-type: background`, `apns-priority: 5`,
`apns-topic: <APNS_BUNDLE_ID>`, `apns-collapse-id: <ev.id>`.

On `410 Gone` or `"Unregistered"` / `"BadDeviceToken"` reasons the Worker
deletes the device row.
