#!/usr/bin/env bash
# Stop: typecheck and run the worker tests when worker TypeScript has
# uncommitted changes. Exit 2 keeps Claude working.
#
# Swift isn't checked here: an Xcode build takes minutes. Run `pnpm ios:test`
# as part of verifying an iOS change.
#
# $CLAUDE_PROJECT_DIR is the main checkout even when the session is editing a
# worktree, so the directory comes from the hook input's cwd.
input=$(cat)
[ "$(jq -r '.stop_hook_active' <<<"$input")" = "true" ] && exit 0

cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$cwd" ] || cwd=$PWD
root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 0

# Nothing to run until this checkout is installed.
[ -d node_modules ] || exit 0

git status --porcelain --untracked-files=all -- worker | grep -q '\.ts$' || exit 0

out=$(pnpm -s typecheck 2>&1 && pnpm -s --filter worker test 2>&1) && exit 0
echo "Typecheck or worker tests failed:" >&2
tail -40 <<<"$out" >&2
exit 2
