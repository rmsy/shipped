#!/usr/bin/env bash
# PostToolUse: format the edited file with prettier; lint worker code with
# eslint. Exit 2 sends the remaining lint errors back to Claude.
#
# $CLAUDE_PROJECT_DIR is the main checkout even when the session is editing a
# worktree, so the root is taken from the edited file, not from that variable.
f=$(jq -r '.tool_input.file_path // empty')
[ -n "$f" ] && [ -f "$f" ] || exit 0

root=$(git -C "$(dirname "$f")" rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 0

# Nothing to run until this checkout is installed.
[ -x node_modules/.bin/prettier ] || exit 0

# ios/ is skipped: prettier ignores it, and there is no Swift formatter or
# linter yet (#13, #14).
case "$f" in "$root"/ios/*) exit 0 ;; esac

node_modules/.bin/prettier --write --ignore-unknown --log-level warn "$f" >/dev/null 2>&1

# The same files and command as lint-staged in package.json.
[[ $f =~ ^"$root"/worker/.*\.(ts|tsx|js|mjs)$ ]] || exit 0
out=$(pnpm --filter worker exec eslint --fix --no-warn-ignored "$f" 2>&1) && exit 0
echo "eslint errors in $f:" >&2
echo "$out" >&2
exit 2
