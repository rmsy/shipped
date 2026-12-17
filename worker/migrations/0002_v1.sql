-- The whole v1 schema (#89). It replaces 0.1's one `devices` table, whose rows
-- are not kept: the only 0.1 install is Isaac's phone, which connects again.
--
-- The Worker keeps only what it needs to deliver unlocks. No GitHub token,
-- link key, email address, commit message, filter or goal is stored here:
-- link keys and emails are kept as hashes (see src/link-keys.ts and
-- src/email-hash.ts). Times are whole Unix seconds, as in the contract.
--
-- Every child row names its account or device with ON DELETE CASCADE, but the
-- code deletes children explicitly too, so nothing depends on D1 enforcing
-- foreign keys.

DROP INDEX IF EXISTS idx_devices_installation;
DROP INDEX IF EXISTS idx_devices_github_login;
DROP TABLE IF EXISTS devices;

-- A linked GitHub account, keyed by GitHub's numeric user ID, which never
-- changes. `login` is the username as GitHub spelled it at the last connect
-- or refresh. A removed account has no row: "removed" is only ever reported.
CREATE TABLE accounts (
  id          INTEGER PRIMARY KEY CHECK (id > 0),
  login       TEXT    NOT NULL,
  state       TEXT    NOT NULL DEFAULT 'active'
                      CHECK (state IN ('active', 'needsReconnect')),
  created_at  INTEGER NOT NULL,
  updated_at  INTEGER NOT NULL
);

-- An account's link keys, as SHA-256 hashes (lower-case hex). An account may
-- hold several: connecting again adds one and keeps the others working.
CREATE TABLE link_keys (
  key_hash    TEXT    PRIMARY KEY CHECK (length(key_hash) = 64),
  account_id  INTEGER NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  created_at  INTEGER NOT NULL
);

CREATE INDEX idx_link_keys_account ON link_keys (account_id);

-- The account's verified email addresses, as HMAC-SHA256 hashes keyed with
-- the EMAIL_HASH_KEY secret, which the database does not hold. Used to match
-- co-authors and commit authors who use a non-noreply address.
CREATE TABLE account_emails (
  account_id  INTEGER NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  email_hash  TEXT    NOT NULL CHECK (length(email_hash) = 64),
  PRIMARY KEY (account_id, email_hash)
);

CREATE INDEX idx_account_emails_hash ON account_emails (email_hash);

-- The Shipped GitHub App installations GitHub confirmed the account can
-- reach, at its last connect or refresh. Only these repos produce pushes for
-- it. A link key can never add to them.
CREATE TABLE account_installations (
  account_id       INTEGER NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  installation_id  INTEGER NOT NULL CHECK (installation_id > 0),
  PRIMARY KEY (account_id, installation_id)
);

CREATE INDEX idx_account_installations_installation
  ON account_installations (installation_id);

-- A device, keyed by its own random ID (the contract's deviceId). A new push
-- token for the same device replaces the old one. `push_mode`,
-- `goal_met_until` and `commits_left` are the device's last
-- `PUT /device/state`, stored exactly as sent; a device that has sent none
-- hears only silent pushes.
CREATE TABLE devices (
  device_id       TEXT    PRIMARY KEY,
  push_token      TEXT    NOT NULL UNIQUE,
  environment     TEXT    NOT NULL CHECK (environment IN ('production', 'sandbox')),
  push_mode       TEXT    NOT NULL DEFAULT 'never'
                          CHECK (push_mode IN ('everyCommit', 'bigMoments', 'never')),
  goal_met_until  INTEGER,
  commits_left    INTEGER CHECK (commits_left >= 0),
  created_at      INTEGER NOT NULL,
  updated_at      INTEGER NOT NULL
);

-- Which devices hear which accounts' commits. Registering again replaces a
-- device's links.
CREATE TABLE device_accounts (
  device_id   TEXT    NOT NULL REFERENCES devices (device_id) ON DELETE CASCADE,
  account_id  INTEGER NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  PRIMARY KEY (device_id, account_id)
);

CREATE INDEX idx_device_accounts_account ON device_accounts (account_id);

-- The 7-day log: one row per counted commit and account, in the contract's
-- form, without the message line, which is never stored. `co_author` is 1
-- when the account is named only in a Co-authored-by line. `written_at` is
-- when the row was written or last changed, for `GET /log?since=`. Rows whose
-- `received_at` is older than 7 days are pruned.
CREATE TABLE commit_log (
  account_id      INTEGER NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  commit_id       TEXT    NOT NULL CHECK (length(commit_id) = 12),
  repo            TEXT    NOT NULL,
  branch          TEXT    NOT NULL,
  default_branch  TEXT    NOT NULL,
  received_at     INTEGER NOT NULL,
  landed_at       INTEGER,
  weight          INTEGER NOT NULL DEFAULT 1 CHECK (weight >= 1),
  squash          INTEGER NOT NULL DEFAULT 0 CHECK (squash IN (0, 1)),
  co_author       INTEGER NOT NULL DEFAULT 0 CHECK (co_author IN (0, 1)),
  written_at      INTEGER NOT NULL,
  PRIMARY KEY (account_id, commit_id)
);

CREATE INDEX idx_commit_log_written ON commit_log (account_id, written_at);
CREATE INDEX idx_commit_log_received ON commit_log (received_at);
