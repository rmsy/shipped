#!/usr/bin/env bash
# Deletes the Xcode build folders of Shipped checkouts that are gone.
#
# Xcode gives every project path its own folder in DerivedData, about 4 GB for
# Shipped, and leaves it there when the checkout is deleted. Checkouts come
# and go in .claude/worktrees, /tmp and elsewhere, and are deleted by hand as
# often as by Claude, so worktree-bootstrap.sh runs this in the background at
# every session start rather than hooking their removal.
#
#   prune-build-folders.sh            delete them, and say which
#   prune-build-folders.sh --dry-run  only list them
#
# A folder goes only if all of this holds; when unsure, it stays:
# - its info.plist says it was built from <checkout>/ios/Shipped.xcodeproj;
# - that checkout has no .git now, so it is no longer a checkout, even if an
#   empty directory was left behind, and we can read the directory it was in;
# - no process has a file open in it.
# A folder with no info.plist names no checkout, so it stays.
#
# By hand, use only --dry-run from Claude's sandboxed shell: lsof can't see
# other processes there, so a folder in use looks free. Hooks aren't sandboxed.
#
# Tested by prune-build-folders.test.sh.
set -uo pipefail

derived=${SHIPPED_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData}
# lsof prints real paths. No such folder: not a Mac, or nothing built yet.
derived=$(cd "$derived" 2>/dev/null && pwd -P) || exit 0
dry_run=false
case "${1:-}" in
"") ;;
--dry-run) dry_run=true ;;
*)
  echo "usage: prune-build-folders.sh [--dry-run]" >&2
  exit 2
  ;;
esac

# Prints the checkout that the build folder $1 was built from, if it is gone.
gone_checkout() {
  local project checkout parent
  [ -d "$1" ] && [ ! -L "$1" ] && [ -f "$1/info.plist" ] || return 1
  project=$(plutil -extract WorkspacePath raw -o - "$1/info.plist" 2>/dev/null) || return 1
  case "$project" in
  # An unplugged disk is not a deleted checkout.
  /Volumes/*) return 1 ;;
  /*/ios/Shipped.xcodeproj) checkout=${project%/ios/Shipped.xcodeproj} ;;
  *) return 1 ;;
  esac
  [ ! -e "$checkout/.git" ] || return 1
  # A path we aren't allowed to look at seems missing too. It is really gone
  # only if we can list the nearest directory that is left.
  parent=$checkout
  while [ ! -d "$parent" ]; do parent=$(dirname "$parent"); done
  ls "$parent/" >/dev/null 2>&1 && [ -x "$parent" ] || return 1
  echo "$checkout"
}

for folder in "$derived"/Shipped-*; do
  checkout=$(gone_checkout "$folder") || continue
  # Listed again for each folder, since deleting the one before took a while.
  # lsof fails over any file it can't read; what it did list still counts,
  # but if it listed nothing, nothing is known to be free.
  open_files=$(lsof -nP -Fn 2>/dev/null)
  [ -n "$open_files" ] || exit 0
  # Not grep <<<, which needs a temporary file: on a full disk it would fail
  # and every folder would look free.
  case "$open_files"$'\n' in
  *"n$folder/"* | *"n$folder"$'\n'*) continue ;;
  esac
  echo "$folder ($checkout is gone)"
  $dry_run && continue
  # info.plist goes last, so that a run cut short is finished by the next.
  find "$folder" -mindepth 1 -maxdepth 1 ! -name info.plist -exec rm -rf {} + &&
    rm -rf "$folder"
done
exit 0
