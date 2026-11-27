#!/usr/bin/env bash
# Set an issue to In Progress on the Shipped project board.
#
#   scripts/issue-start.sh 23   that issue
#   scripts/issue-start.sh      the issue the current branch is named after:
#                               <type>/<number>-<slug>, or the name Claude gives
#                               a worktree branch, worktree-<type>+<number>-<slug>
set -euo pipefail

owner=rmsy
project=4 # https://github.com/users/rmsy/projects/4

issue="${1:-}"
if [ -z "$issue" ]; then
  branch=$(git branch --show-current)
  if [[ "$branch" =~ ^(worktree-)?[a-z]+[/+]([0-9]+)- ]]; then
    issue="${BASH_REMATCH[2]}"
  else
    echo "Branch '$branch' isn't named after an issue; project board left alone."
    exit 0
  fi
fi

read -r state url < <(gh issue view "$issue" --json state,url --jq '"\(.state) \(.url)"')
# gh issue view also resolves pull request numbers.
if [[ "$url" != */issues/* ]]; then
  echo "#$issue is a pull request, not an issue; project board left alone."
  exit 0
fi
if [ "$state" != "OPEN" ]; then
  echo "#$issue is not open; project board left alone."
  exit 0
fi

# Adding is a no-op when the issue is already on the board.
gh project item-add "$project" --owner "$owner" --url "$url" >/dev/null
gh project item-edit "$project" --owner "$owner" --url "$url" \
  --field Status --value "In Progress" >/dev/null
echo "#$issue is In Progress on the project board: $url"
