-- Shipped devices table: maps an APNs device token to a GitHub App installation
-- plus the user's github_login, so the Worker can target silent pushes per user.
-- One row per (apns_token, installation_id) pair.

CREATE TABLE IF NOT EXISTS devices (
  apns_token       TEXT NOT NULL,
  github_login     TEXT NOT NULL,
  installation_id  INTEGER NOT NULL,
  bundle_id        TEXT NOT NULL,
  env              TEXT NOT NULL CHECK (env IN ('prod', 'dev')),
  created_at       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  last_seen        TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  PRIMARY KEY (apns_token, installation_id)
);

CREATE INDEX IF NOT EXISTS idx_devices_installation
  ON devices (installation_id);

CREATE INDEX IF NOT EXISTS idx_devices_github_login
  ON devices (github_login);
