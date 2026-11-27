#!/usr/bin/env bash
# Stop: typecheck and run the worker tests when worker TypeScript has
# uncommitted changes. Exit 2 keeps Claude working.
#
# Swift isn't checked here: an Xcode build takes minutes. Run `pnpm ios:test`
# as part of verifying an iOS change.
[ "$(jq -r '.stop_hook_active')" = "true" ] && exit 0
cd "$CLAUDE_PROJECT_DIR" || exit 0

git status --porcelain --untracked-files=all -- worker | grep -q '\.ts$' || exit 0

out=$(pnpm -s typecheck 2>&1 && pnpm -s --filter worker test 2>&1) && exit 0
echo "Typecheck or worker tests failed:" >&2
tail -40 <<<"$out" >&2
exit 2
