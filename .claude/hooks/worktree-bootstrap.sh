#!/usr/bin/env bash
# SessionStart: get a newly created worktree ready to work in.
#
# Claude creates the worktree and copies the files listed in .worktreeinclude.
# This installs what a fresh checkout still lacks and gives back the pool
# simulators of worktrees that are gone. It takes no simulator itself:
# scripts/ios-sim.sh hands one out when a session first needs it.
#
# First, in every session and any checkout, it starts deleting the Xcode build
# folders of checkouts that are gone (prune-build-folders.sh), in the
# background, since that can be tens of gigabytes. A session that makes its
# worktree itself, with git, starts in the primary checkout, so waiting for a
# new worktree's first session would miss most of them.
#
# The rest does nothing in the primary checkout, or once a worktree is set up.
# Never blocks the session: a failed step is reported to Claude, and setup is
# tried again on the next start.
#
# $CLAUDE_PROJECT_DIR is the main checkout even when the session is in a
# worktree, so the directory comes from the hook input's cwd.
cwd=$(jq -r '.cwd // empty' 2>/dev/null)
nohup "$(dirname "$0")"/prune-build-folders.sh </dev/null >/dev/null 2>&1 &
cd "${cwd:-$PWD}" || exit 0
cd "$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0

git_dir=$(git rev-parse --absolute-git-dir 2>/dev/null) || exit 0
common_dir=$(git rev-parse --path-format=absolute --git-common-dir)
[ "$git_dir" = "$common_dir" ] && exit 0

marker="$git_dir/shipped-bootstrapped"
[ -f "$marker" ] && exit 0

log="$git_dir/shipped-bootstrap.log"
: >"$log"
failed=()
step() { bash -c "$1" >>"$log" 2>&1 || failed+=("$1"); }

step 'pnpm install'
# The Xcode project is generated and gitignored, so a new worktree has none.
step 'cd ios && bundle install && xcodegen'
scripts/ios-sim.sh --prune >>"$log" 2>&1

if [ ${#failed[@]} -eq 0 ]; then
  touch "$marker"
  echo "Worktree set up: dependencies installed, Xcode project generated."
else
  echo "Worktree setup is incomplete. These steps failed (log: $log):"
  printf -- '- %s\n' "${failed[@]}"
  echo "Run them by hand before verifying anything."
fi

exit 0
