#!/usr/bin/env bash
# Simulators come from a pool that every checkout on this Mac shares, one
# checkout at a time, so test runs in separate worktrees don't share a device
# (they would collide, and every worktree installs the same bundle ID).
#
# Why a pool: Claude Desktop asks before Claude drives a simulator, and
# remembers the answer by the simulator's UDID. A new simulator per worktree
# meant a new prompt per worktree. A pool simulator is allowed once and then
# reused. Pool simulators are named Shipped-sim-1, Shipped-sim-2 and so on,
# and this script deletes one only once its runtime is gone.
#
#   scripts/ios-sim.sh            print this checkout's simulator UDID: the one
#                                 it holds, else a free one from the pool, else
#                                 a new one added to the pool, slimmed with
#                                 simslim when installed. It never waits for
#                                 a simulator to come free.
#   scripts/ios-sim.sh --name     the same, but print its name, which is how
#                                 Claude's simulator tools pick a device
#   scripts/ios-sim.sh --release  give this checkout's simulator back
#   scripts/ios-sim.sh --prune    give back the simulators of checkouts that
#                                 are gone, and delete the old per-worktree
#                                 Shipped-wt-* simulators of worktrees that
#                                 are gone, and the pool simulators whose
#                                 runtime is gone
#
# A pool simulator is free when no checkout holds it, when the checkout that
# held it is gone, or when it is shut down and has been neither booted nor
# asked for by its checkout in SHIPPED_SIM_IDLE_MINUTES (default 120). Each
# call renews the hold, so ask this script for the UDID each time rather than
# reusing an old answer. Holds are files in SHIPPED_SIM_HOLDS (default
# ~/Library/Caches/shipped-simulators), one per simulator, named by its UDID
# and holding the checkout's path.
set -euo pipefail

pool_prefix="Shipped-sim-"
legacy_prefix="Shipped-wt-"
idle_minutes=${SHIPPED_SIM_IDLE_MINUTES:-120}
holds=${SHIPPED_SIM_HOLDS:-$HOME/Library/Caches/shipped-simulators}
root=$(git rev-parse --show-toplevel)
mode=${1:-}

case "$mode" in
"" | --name | --release | --prune | --pick) ;;
*)
  echo "usage: scripts/ios-sim.sh [--name | --release | --prune]" >&2
  exit 2
  ;;
esac

# "<udid> <name> <minutes since its last boot> <available> <state>" for every
# simulator whose name starts with $1. Xcode 27 calls the last boot
# lastUsedAt; older ones lastBootedAt. Our names have no spaces; the state
# ("Booted", "Shutdown") is last.
simulators() {
  xcrun simctl list devices -j |
    jq -r --arg prefix "$1" '
      .devices[][] | select(.name | startswith($prefix))
      | (try (.lastBootedAt // .lastUsedAt | sub("\\.[0-9]+"; "") | fromdateiso8601) catch 0) as $booted
      | "\(.udid) \(.name) \((now - $booted) / 60 | floor) \(.isAvailable != false) \(.state)"'
}

# Whether the checkout at $1 still exists.
checkout_exists() {
  [ -n "$1" ] && [ -e "$1/.git" ]
}

# Runs "$@" holding the lock on the holds, so two checkouts never take the
# same simulator. perl takes it, since macOS has no flock(1); the lock goes
# when the command ends, however it ends.
locked() {
  mkdir -p "$holds"
  SHIPPED_SIM_LOCKED=1 perl -MFcntl=:flock -e '
    $^F = 1000; # keep the lock open in the command that exec starts
    open(my $lock, ">>", shift) or die "ios-sim.sh: $!\n";
    flock($lock, LOCK_EX) or die "ios-sim.sh: $!\n";
    exec @ARGV or die "ios-sim.sh: $!\n";' "$holds/.lock" "$@"
}

if [ "${SHIPPED_SIM_LOCKED:-}" != 1 ]; then
  case "$mode" in
  --release | --prune) locked "$0" "$mode" ;;
  "" | --name)
    pick=$(locked "$0" --pick)
    read -r udid name new <<<"$pick"
    if [ "$new" = true ]; then
      echo "Added $name to the simulator pool. Claude Desktop asks once before Claude first uses it." >&2
      # Slim it before its first boot, so several fit in memory at once. It
      # stays shut down. Optional: without simslim it is simply stock.
      if command -v simslim >/dev/null; then
        simslim on "$udid" --preserve-boot-state --profile "$root/ios/simslim.json" >&2 ||
          echo "simslim could not slim $name; it runs stock." >&2
      else
        echo "simslim is not installed, so $name runs stock: brew install mobai-app/tap/simslim" >&2
      fi
    fi
    if [ "$mode" = --name ]; then echo "$name"; else echo "$udid"; fi
    ;;
  *) exit 2 ;;
  esac
  exit
fi

# From here on, this run holds the lock.
case "$mode" in
--release)
  for hold in "$holds"/*; do
    if [ -f "$hold" ] && [ "$(cat "$hold")" = "$root" ]; then rm -f "$hold"; fi
  done
  ;;
--prune)
  pool=$(simulators "$pool_prefix")
  # A simulator whose runtime is gone (after an Xcode update) can't boot again.
  while read -r udid name _ available _; do
    if [ "$available" = false ]; then
      xcrun simctl delete "$udid"
      echo "Deleted simulator $name: its runtime is gone." >&2
    fi
  done <<<"$pool"
  for hold in "$holds"/*; do
    [ -f "$hold" ] || continue
    if ! checkout_exists "$(cat "$hold")" ||
      ! grep -q "^${hold##*/} .* true " <<<"$pool"; then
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
  ;;
--pick)
  every=$(simulators "$pool_prefix")
  # The ones that can boot, lowest number first.
  pool=$(awk -v prefix="$pool_prefix" \
    '$4 == "true" { n = $2; sub(prefix, "", n); print n + 0, $0 }' <<<"$every" |
    sort -n | cut -d' ' -f2-)

  # The one this checkout holds already, then a free one.
  pick=""
  while read -r udid name _; do
    if [ -n "$udid" ] && [ "$(cat "$holds/$udid" 2>/dev/null || true)" = "$root" ]; then
      pick="$udid $name"
      break
    fi
  done <<<"$pool"
  if [ -z "$pick" ]; then
    while read -r udid name since_boot _ state; do
      [ -n "$udid" ] || continue
      hold="$holds/$udid"
      if ! checkout_exists "$(cat "$hold" 2>/dev/null || true)" ||
        { [ "$state" = Shutdown ] && [ "$since_boot" -ge "$idle_minutes" ] &&
          [ -n "$(find "$hold" -mmin +"$idle_minutes")" ]; }; then
        pick="$udid $name"
        break
      fi
    done <<<"$pool"
  fi

  new=false
  if [ -z "$pick" ]; then
    # None free: add one, with the lowest number no simulator has, so a name
    # is never used twice. Claude Desktop will ask once before Claude first
    # uses it.
    n=1
    while grep -q "^[^ ]* $pool_prefix$n " <<<"$every"; do n=$((n + 1)); done
    name="$pool_prefix$n"
    # With no runtime named, simctl picks the newest one the device type supports.
    pick="$(xcrun simctl create "$name" com.apple.CoreSimulator.SimDeviceType.iPhone-17) $name"
    new=true
  fi
  read -r udid name <<<"$pick"
  echo "$root" >"$holds/$udid"
  echo "$udid $name $new"
  ;;
esac
