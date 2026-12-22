-- What the Worker knows of app versions (#375): which are still in use, the
-- oldest one it supports, and which one each device runs. See "App versions"
-- in README.md. It only adds, so the Worker already deployed runs on it.

-- Each released app version that has called, and the last day it did (UTC,
-- YYYY-MM-DD). It counts versions, not people: nothing here names a device,
-- an account or an address.
CREATE TABLE app_versions (
  version    TEXT PRIMARY KEY,
  last_seen  TEXT NOT NULL CHECK (last_seen GLOB '????-??-??')
);

-- The minimum supported app version: one row, or none until the daily job
-- first sets it. It is only ever raised. `raised_at` is in Unix seconds.
CREATE TABLE minimum_app_version (
  id         INTEGER PRIMARY KEY CHECK (id = 1),
  version    TEXT    NOT NULL,
  raised_at  INTEGER NOT NULL
);

-- The app version and build a device last registered with, such as
-- "1.0 (42)". NULL when it named none, which means before 1.0.
ALTER TABLE devices ADD COLUMN app_version TEXT;
