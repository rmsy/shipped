-- The 7-day log with the repo in its key (#546): one row per counted commit,
-- account and repo, so a commit seen in two repos (a fork and its upstream)
-- keeps each one's own branch and landing. Columns as in commit_log, whose
-- place it takes. A repo's name compares in any case, in the key too.
CREATE TABLE commit_sightings (
  account_id      INTEGER NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  commit_id       TEXT    NOT NULL CHECK (length(commit_id) = 12),
  repo            TEXT    NOT NULL COLLATE NOCASE,
  branch          TEXT    NOT NULL,
  default_branch  TEXT    NOT NULL,
  received_at     INTEGER NOT NULL,
  landed_at       INTEGER,
  weight          INTEGER NOT NULL DEFAULT 1 CHECK (weight >= 1),
  squash          INTEGER NOT NULL DEFAULT 0 CHECK (squash IN (0, 1)),
  co_author       INTEGER NOT NULL DEFAULT 0 CHECK (co_author IN (0, 1)),
  written_at      INTEGER NOT NULL,
  PRIMARY KEY (account_id, commit_id, repo)
);

CREATE INDEX idx_commit_sightings_written ON commit_sightings (account_id, written_at);
CREATE INDEX idx_commit_sightings_received ON commit_sightings (received_at);
CREATE INDEX idx_commit_sightings_commit ON commit_sightings (commit_id);

-- commit_log stays, unchanged, because the Worker already deployed writes to
-- it until the next deploy, and again after a rollback. The triggers carry
-- what it writes there into the new table, and drop an old row with its new
-- one, so the next Worker never names commit_log. A later migration drops the
-- old table and the triggers.
--
-- BEGIN and END are upper case on purpose: D1 refuses a remote migration
-- whose triggers have them in lower case.

-- Every arrival and every noted pull request. BEFORE, because it sees the row
-- as the old Worker sent it, with its own repo; AFTER would see it already
-- merged into the row of whichever repo came first. An arrival replaces a
-- pending squash (received_at 0) rather than taking its weight: the old
-- Worker has just completed or dropped the ones it knows, so one still here
-- was noted by the new Worker, and only a push alone earns its weight.
CREATE TRIGGER commit_log_arrival BEFORE INSERT ON commit_log
BEGIN
  INSERT INTO commit_sightings
    (account_id, commit_id, repo, branch, default_branch, received_at,
     landed_at, weight, squash, co_author, written_at)
  VALUES
    (NEW.account_id, NEW.commit_id, NEW.repo, NEW.branch, NEW.default_branch,
     NEW.received_at, NEW.landed_at, NEW.weight, NEW.squash, NEW.co_author,
     NEW.written_at)
  ON CONFLICT (account_id, commit_id, repo) DO UPDATE SET
    branch         = iif(received_at = 0, excluded.branch, branch),
    default_branch = iif(received_at = 0, excluded.default_branch,
                         default_branch),
    received_at    = iif(received_at = 0, excluded.received_at,
                         min(received_at, excluded.received_at)),
    landed_at      = coalesce(min(landed_at, excluded.landed_at),
                              landed_at, excluded.landed_at),
    weight         = iif(received_at = 0, excluded.weight,
                         max(weight, excluded.weight)),
    squash         = iif(received_at = 0, excluded.squash,
                         max(squash, excluded.squash)),
    co_author      = max(co_author, excluded.co_author),
    written_at     = max(written_at, excluded.written_at)
  WHERE excluded.received_at <> 0 OR received_at = 0;
END;

-- A pending squash (received_at 0) completed by its push: the one old
-- statement that sets the repo.
CREATE TRIGGER commit_log_completed AFTER UPDATE OF repo ON commit_log
BEGIN
  UPDATE commit_sightings
     SET repo = NEW.repo, branch = NEW.branch,
         default_branch = NEW.default_branch, received_at = NEW.received_at,
         landed_at = NEW.landed_at, written_at = NEW.written_at
   WHERE account_id = NEW.account_id AND commit_id = NEW.commit_id
     AND repo = NEW.repo AND received_at = 0;
END;

-- A squash's weight spread to the commit's other rows in its repo.
CREATE TRIGGER commit_log_raised AFTER UPDATE OF weight, squash ON commit_log
WHEN NEW.received_at <> 0
BEGIN
  UPDATE commit_sightings
     SET weight = max(weight, NEW.weight), squash = max(squash, NEW.squash),
         written_at = max(written_at, NEW.written_at)
   WHERE account_id = NEW.account_id AND commit_id = NEW.commit_id
     AND repo = NEW.repo AND received_at <> 0
     AND (weight < NEW.weight OR squash < NEW.squash);
END;

-- A pending squash deleted because its pull request wasn't one. The old
-- Worker's other deletions are its daily prune, which the new table has its
-- own of, and a removed account's, which the foreign key covers.
CREATE TRIGGER commit_log_dropped AFTER DELETE ON commit_log
WHEN OLD.received_at = 0
BEGIN
  DELETE FROM commit_sightings
   WHERE account_id = OLD.account_id AND commit_id = OLD.commit_id
     AND repo = OLD.repo AND received_at = 0;
END;

CREATE TRIGGER commit_sightings_deleted AFTER DELETE ON commit_sightings
BEGIN
  DELETE FROM commit_log
   WHERE account_id = OLD.account_id AND commit_id = OLD.commit_id
     AND repo = OLD.repo COLLATE NOCASE;
END;

-- After the triggers, so nothing written in between is left out.
INSERT INTO commit_sightings
  (account_id, commit_id, repo, branch, default_branch, received_at,
   landed_at, weight, squash, co_author, written_at)
SELECT account_id, commit_id, repo, branch, default_branch, received_at,
       landed_at, weight, squash, co_author, written_at
  FROM commit_log WHERE true
ON CONFLICT (account_id, commit_id, repo) DO NOTHING;
