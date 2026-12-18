-- The webhook finds a commit's rows by its ID alone, for every account at once
-- (src/log.ts: writeCounted, notePullRequest and the squash spread). The
-- primary key leads with account_id, so without this index each of those
-- lookups scans the whole 7-day log (#309). Index only: no table or row
-- changes, so it can be applied before or with the deploy that ships it.

CREATE INDEX idx_commit_log_commit ON commit_log (commit_id);
