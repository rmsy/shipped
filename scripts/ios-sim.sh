#!/usr/bin/env bash
# Simulators come from a pool that every checkout on this Mac shares, one
# checkout at a time, so test runs in separate worktrees don't share a device
# (they would collide, and every worktree installs the same bundle ID).
#
# Why a pool: Claude Desktop asks before Claude drives a simulator, and
# remembers the answer by the simulator's UDID. A new simulator per worktree
# meant a new prompt per worktree. A pool simulator is allowed once and then
# reused. Pool simulators are named Shipped-sim-1, Shipped-sim-2 and so on,
# and this script never deletes one.
#
#   scripts/ios-sim.sh            print this checkout's simulator UDID: the one
#                                 it holds, else a free one from the pool, else
#                                 a new one added to the pool and slimmed with
#                                 simslim when installed
#   scripts/ios-sim.sh --name     the same, but print its name, which is how
#                                 Claude's simulator tools pick a device
#   scripts/ios-sim.sh --release  give this checkout's simulator back
#   scripts/ios-sim.sh --prune    give back the simulators of checkouts that
#                                 are gone, and delete the old per-worktree
#                                 Shipped-wt-* simulators of worktrees that
#                                 are gone
#
# A pool simulator is free when no checkout holds it, when the checkout that
# held it is gone, or when it is shut down and that checkout hasn't asked for
# it in SHIPPED_SIM_IDLE_MINUTES (default 120). Each call renews the hold, so
# ask this script for the UDID each time rather than reusing an old answer.
# Holds are files in SHIPPED_SIM_HOLDS (default
# ~/Library/Caches/shipped-simulators), one per simulator, named by its UDID
# and holding the checkout's path.
set -euo pipefail

pool_prefix="Shipped-sim-"
legacy_prefix="Shipped-wt-"
idle_minutes=${SHIPPED_SIM_IDLE_MINUTES:-120}
holds=${SHIPPED_SIM_HOLDS:-$HOME/Library/Caches/shipped-simulators}
root=$(git rev-parse --show-toplevel)

# "<udid> <name> <state>" for every available simulator whose name starts
# with $1. Our names have no spaces; the state ("Booted", "Shutdown") is last.
simulators() {
  xcrun simctl list devices -j |
    jq -r --arg prefix "$1" \
      '.devices[][] | select(.isAvailable != false and (.name | startswith($prefix)))
        | "\(.udid) \(.name) \(.state)"'
}

# Whether the checkout at $1 still exists.
checkout_exists() {
  [ -n "$1" ] && [ -e "$1/.git" ]
}

# Serialize everything that reads or changes holds. A lock left behind by a
# killed run is taken over after two minutes; nothing slow runs under it.
mkdir -p "$holds"
lock="$holds/.lock"
until mkdir "$lock" 2>/dev/null; do
  if [ -n "$(find "$lock" -maxdepth 0 -mmin +2 2>/dev/null)" ]; then
    rmdir "$lock" 2>/dev/null || true
  else
    sleep 0.2
  fi
done
trap 'rmdir "$lock" 2>/dev/null || true' EXIT

case "${1:-}" in
--prune)
  known=$(simulators "$pool_prefix")
  for hold in "$holds"/*; do
    [ -f "$hold" ] || continue
    if ! checkout_exists "$(cat "$hold")" || ! grep -q "^${hold##*/} " <<<"$known"; then
      rm -f "$hold"
    fi
  done
  live=$(git worktree list --porcelain | sed -n 's|^worktree .*/||p')
  simulators "$legacy_prefix" | while read -r udid name _; do
    if ! grep -qxF -- "${name#"$legacy_prefix"}" <<<"$live"; then
      xcrun simctl delete "$udid"
      echo "Deleted simulator $name: its worktree is gone." >&2
    fi
  done
  exit 0
  ;;
--release)
  for hold in "$holds"/*; do
    if [ -f "$hold" ] && [ "$(cat "$hold")" = "$root" ]; then rm -f "$hold"; fi
  done
  exit 0
  ;;
--name | "") ;;
*)
  echo "usage: scripts/ios-sim.sh [--name | --release | --prune]" >&2
  exit 2
  ;;
esac

# Lowest number first, so the pool's first simulators are the busy ones.
pool=$(simulators "$pool_prefix" |
  awk -v prefix="$pool_prefix" '{ n = $2; sub(prefix, "", n); print n + 0, $0 }' |
  sort -n | cut -d' ' -f2-)

# The one this checkout holds already, then a free one.
pick=""
while read -r udid name state; do
  [ -n "$udid" ] || continue
  holder=$(cat "$holds/$udid" 2>/dev/null || true)
  if [ "$holder" = "$root" ]; then
    pick="$udid $name"
    break
  fi
done <<<"$pool"
if [ -z "$pick" ]; then
  while read -r udid name state; do
    [ -n "$udid" ] || continue
    hold="$holds/$udid"
    holder=$(cat "$hold" 2>/dev/null || true)
    if ! checkout_exists "$holder" ||
      { [ "$state" = "Shutdown" ] && [ -n "$(find "$hold" -mmin +"$idle_minutes")" ]; }; then
      pick="$udid $name"
      break
    fi
  done <<<"$pool"
fi

new=false
if [ -z "$pick" ]; then
  # None free: add one, with the lowest number not taken. Claude Desktop will
  # ask once before Claude first uses it.
  n=1
  while grep -q " $pool_prefix$n " <<<"$pool "; do n=$((n + 1)); done
  name="$pool_prefix$n"
  # With no runtime named, simctl picks the newest one the device type supports.
  pick="$(xcrun simctl create "$name" com.apple.CoreSimulator.SimDeviceType.iPhone-17) $name"
  new=true
  echo "Added $name to the simulator pool. Claude Desktop asks once before Claude first uses it." >&2
fi
read -r udid name <<<"$pick"
echo "$root" >"$holds/$udid"
rmdir "$lock"
trap - EXIT

if $new; then
  # Slim it before its first boot, so several fit in memory at once. It stays
  # shut down. Optional: without simslim the simulator is simply stock.
  if command -v simslim >/dev/null; then
    simslim on "$udid" --preserve-boot-state --profile "$root/ios/simslim.json" >&2 ||
      echo "simslim could not slim $name; it runs stock." >&2
  else
    echo "simslim is not installed, so $name runs stock: brew install mobai-app/tap/simslim" >&2
  fi
fi

if [ "${1:-}" = "--name" ]; then echo "$name"; else echo "$udid"; fi
