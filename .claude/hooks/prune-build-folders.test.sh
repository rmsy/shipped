#!/usr/bin/env bash
# Checks which build folders prune-build-folders.sh deletes, on a made-up
# DerivedData with a fake `plutil`, `lsof` and `ls`, so it runs anywhere:
# .claude/hooks/prune-build-folders.test.sh
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/prune-build-folders.sh
# Under TMPDIR, which Claude Code's sandbox allows and macOS's mktemp -d ignores.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/prune-build-folders-test.XXXXXX")
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT

# Here an info.plist holds just its WorkspacePath, lsof lists $FAKE_OPEN, and
# ls can't read a directory called private.
mkdir "$tmp/bin"
cat >"$tmp/bin/plutil" <<'EOF'
#!/bin/sh
for last; do :; done
exec cat "$last"
EOF
cat >"$tmp/bin/lsof" <<'EOF'
#!/bin/sh
cat "$FAKE_OPEN"
exit 1
EOF
REAL_LS=$(command -v ls)
export REAL_LS
cat >"$tmp/bin/ls" <<'EOF'
#!/bin/sh
case "$1" in */private/) exit 1 ;; esac
exec "$REAL_LS" "$@"
EOF
chmod +x "$tmp/bin/plutil" "$tmp/bin/lsof" "$tmp/bin/ls"
export PATH="$tmp/bin:$PATH"
export FAKE_OPEN="$tmp/open"
export SHIPPED_DERIVED_DATA="$tmp/DerivedData"

folder() {
  mkdir -p "$SHIPPED_DERIVED_DATA/$1/Build"
  [ -z "${2:-}" ] || printf '%s' "$2" >"$SHIPPED_DERIVED_DATA/$1/info.plist"
}
# A worktree's .git is a file; a clone's is a directory.
mkdir -p "$tmp/clone/.git" "$tmp/worktree" "$tmp/husk/.claude"
touch "$tmp/worktree/.git"
folder Shipped-clone "$tmp/clone/ios/Shipped.xcodeproj"
folder Shipped-worktree "$tmp/worktree/ios/Shipped.xcodeproj"
folder Shipped-gone "$tmp/gone away/ios/Shipped.xcodeproj"
folder Shipped-husk "$tmp/husk/ios/Shipped.xcodeproj"
folder Shipped-open "$tmp/gone2/ios/Shipped.xcodeproj"
folder Shipped-noplist
# The fake `ls` refuses to list it, as macOS does for a
# folder the app isn't allowed into.
mkdir "$tmp/private"
folder Shipped-private "$tmp/private/shipped/ios/Shipped.xcodeproj"
folder Shipped-disk "/Volumes/Away/shipped/ios/Shipped.xcodeproj"
folder Shipped-otherapp "$tmp/other/Shipped.xcodeproj"
folder Strava-gone "$tmp/strava/ios/Strava.xcodeproj"
folder ModuleCache.noindex
ln -s "$tmp/clone" "$SHIPPED_DERIVED_DATA/Shipped-link"

failed=0
expect() {
  if [ "$2" = "$3" ]; then
    echo "ok: $1"
  else
    echo "FAIL: $1: expected '$2', got '$3'"
    failed=1
  fi
}
left() { find "$SHIPPED_DERIVED_DATA" -mindepth 1 -maxdepth 1 ! -name '.*' | sed 's|.*/||' | LC_ALL=C sort | tr '\n' ' '; }
all=$(left)

: >"$FAKE_OPEN"
"$script" >/dev/null
expect "if the open files can't be listed, nothing goes" "$all" "$(left)"

printf 'p1\nn%s\n' "$SHIPPED_DERIVED_DATA/Shipped-open/Build/db" >"$FAKE_OPEN"
expect "--dry-run lists the gone checkouts' folders" \
  "$(printf '%s\n' "$SHIPPED_DERIVED_DATA/Shipped-gone ($tmp/gone away is gone)" "$SHIPPED_DERIVED_DATA/Shipped-husk ($tmp/husk is gone)")" \
  "$("$script" --dry-run)"
expect "and deletes nothing" "$all" "$(left)"

"$script" >/dev/null
expect "only the gone checkouts' folders that nothing has open go" \
  "ModuleCache.noindex Shipped-clone Shipped-disk Shipped-link Shipped-noplist Shipped-open Shipped-otherapp Shipped-private Shipped-worktree Strava-gone " \
  "$(left)"
expect "a second run finds nothing" "" "$("$script")"
expect "without DerivedData it does nothing" "" "$(SHIPPED_DERIVED_DATA="$tmp/none" "$script" 2>&1)"

[ "$failed" -eq 0 ] && echo "prune-build-folders.sh: all cases pass"
exit "$failed"
