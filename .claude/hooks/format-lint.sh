#!/usr/bin/env bash
# PostToolUse: format the edited file with prettier; lint worker code with
# eslint. Exit 2 sends the remaining lint errors back to Claude.
f=$(jq -r '.tool_input.file_path // empty')

# Only files of this checkout. ios/ is skipped before anything starts: prettier
# ignores it, and there is no Swift formatter or linter yet (#13, #14).
[[ -f $f && $f == "$CLAUDE_PROJECT_DIR"/* && $f != "$CLAUDE_PROJECT_DIR"/ios/* ]] || exit 0
cd "$CLAUDE_PROJECT_DIR" || exit 0

node_modules/.bin/prettier --write --ignore-unknown --log-level warn "$f" >/dev/null 2>&1

# The same files and command as lint-staged in package.json.
[[ $f =~ ^"$CLAUDE_PROJECT_DIR"/worker/.*\.(ts|tsx|js|mjs)$ ]] || exit 0
out=$(pnpm --filter worker exec eslint --fix --no-warn-ignored "$f" 2>&1) && exit 0
echo "eslint errors in $f:" >&2
echo "$out" >&2
exit 2
