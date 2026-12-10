#!/usr/bin/env bash
# One simulator per checkout, so test runs in separate worktrees don't share a
# device (they would collide, and every worktree installs the same bundle ID).
#
#   scripts/ios-sim.sh           print this checkout's simulator UDID, creating
#                                the simulator if it doesn't exist yet and
#                                slimming it with simslim when installed
#   scripts/ios-sim.sh --prune   delete the simulators of worktrees that are gone
set -euo pipefail

prefix="Shipped-wt-"

# "<udid> <name>" for every simulator this script created.
our_simulators() {
  xcrun simctl list devices -j |
    jq -r --arg prefix "$prefix" \
      '.devices[][] | select(.name | startswith($prefix)) | "\(.udid) \(.name)"'
}

if [ "${1:-}" = "--prune" ]; then
  live=$(git worktree list --porcelain | sed -n 's|^worktree .*/||p')
  our_simulators | while read -r udid name; do
    if ! grep -qxF -- "${name#"$prefix"}" <<<"$live"; then
      xcrun simctl delete "$udid"
      echo "Deleted simulator $name: its worktree is gone." >&2
    fi
  done
  exit 0
fi

root=$(git rev-parse --show-toplevel)
name="$prefix$(basename "$root")"

udid=$(our_simulators | awk -v name="$name" '$2 == name && !found { print $1; found = 1 }')
if [ -z "$udid" ]; then
  # With no runtime named, simctl picks the newest one the device type supports.
  udid=$(xcrun simctl create "$name" com.apple.CoreSimulator.SimDeviceType.iPhone-17)
  # Slim it before its first boot, so several fit in memory at once. It stays
  # shut down. Optional: without simslim the simulator is simply stock.
  if command -v simslim >/dev/null; then
    simslim on "$udid" --preserve-boot-state --profile "$root/ios/simslim.json" >&2 ||
      echo "simslim could not slim $name; it runs stock." >&2
  else
    echo "simslim is not installed, so $name runs stock: brew install mobai-app/tap/simslim" >&2
  fi
fi
echo "$udid"
