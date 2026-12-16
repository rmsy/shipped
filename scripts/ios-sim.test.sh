#!/usr/bin/env bash
# Checks how ios-sim.sh hands out pool simulators, against a fake `xcrun
# simctl` that keeps its devices in a JSON file, so it runs anywhere with git
# and jq: scripts/ios-sim.test.sh
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/ios-sim.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# The fake xcrun: `simctl list devices -j`, `simctl create <name> <type>`
# (booted state "Shutdown"), `simctl delete <udid>`. A fake simslim does
# nothing, so a real one on this machine isn't run on fake devices.
mkdir "$tmp/bin"
export FAKE_DEVICES="$tmp/devices.json"
echo '{"devices":{"iOS-26-4":[]}}' >"$FAKE_DEVICES"
cat >"$tmp/bin/xcrun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[ "$1" = simctl ] || exit 1
devices=$(cat "$FAKE_DEVICES")
case "$2" in
list) echo "$devices" ;;
create)
  udid=$(printf '%08X-0000-4000-8000-%012d' "$RANDOM" "$RANDOM")
  jq --arg udid "$udid" --arg name "$3" \
    '.devices["iOS-26-4"] += [{udid: $udid, name: $name, state: "Shutdown", isAvailable: true}]' \
    <<<"$devices" >"$FAKE_DEVICES"
  echo "$udid"
  ;;
delete) jq --arg udid "$3" '.devices[] |= map(select(.udid != $udid))' <<<"$devices" >"$FAKE_DEVICES" ;;
*) exit 1 ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/simslim"
chmod +x "$tmp/bin/xcrun" "$tmp/bin/simslim"
export PATH="$tmp/bin:$PATH"
export SHIPPED_SIM_HOLDS="$tmp/holds"

# A repository with worktrees a to e.
git init -q "$tmp/repo"
git -C "$tmp/repo" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
for wt in a b c d e; do git -C "$tmp/repo" worktree add -q --detach "$tmp/$wt"; done

failed=0
sim() { (cd "$tmp/$1" && "$script" "${@:2}" 2>/dev/null); }
name_of() { jq -r --arg udid "$1" '.devices[][] | select(.udid == $udid) | .name' "$FAKE_DEVICES"; }
count() { jq '[.devices[][]] | length' "$FAKE_DEVICES"; }
set_state() {
  jq --arg udid "$1" --arg state "$2" '(.devices[][] | select(.udid == $udid) | .state) = $state' \
    "$FAKE_DEVICES" >"$tmp/next.json" && mv "$tmp/next.json" "$FAKE_DEVICES"
}
expect() {
  if [ "$2" = "$3" ]; then
    echo "ok: $1"
  else
    echo "FAIL: $1: expected '$2', got '$3'"
    failed=1
  fi
}

a=$(sim a)
expect "the first checkout adds Shipped-sim-1" Shipped-sim-1 "$(name_of "$a")"
expect "asking again gives the same simulator" "$a" "$(sim a)"
expect "--name prints its name" Shipped-sim-1 "$(sim a --name)"
b=$(sim b)
expect "a second checkout adds Shipped-sim-2" Shipped-sim-2 "$(name_of "$b")"

sim a --release
c=$(sim c)
expect "a released simulator goes to the next checkout" "$a" "$c"
expect "and no simulator is added" 2 "$(count)"

git -C "$tmp/repo" worktree remove "$tmp/b"
d=$(sim d)
expect "a gone checkout's simulator goes to the next one" "$b" "$d"

touch -t 200001010000 "$SHIPPED_SIM_HOLDS/$c"
set_state "$c" Booted
e=$(sim e)
expect "a booted simulator stays held, however idle" Shipped-sim-3 "$(name_of "$e")"
sim e --release
set_state "$c" Shutdown
expect "a shut-down simulator idle past the limit goes to the next one" "$c" "$(sim e)"
expect "and its old holder gets the free one" "$e" "$(sim c)"

# --prune: old per-worktree simulators go with their worktree; the pool stays.
xcrun simctl create Shipped-wt-d x >/dev/null
xcrun simctl create Shipped-wt-gone x >/dev/null
rm -rf "$tmp/d"
git -C "$tmp/repo" worktree prune
sim a --prune
expect "--prune deletes the gone worktree's old simulators and keeps the pool" \
  "Shipped-sim-1 Shipped-sim-2 Shipped-sim-3" \
  "$(jq -r '[.devices[][].name] | sort | join(" ")' "$FAKE_DEVICES")"
expect "--prune drops the gone checkout's hold" "" "$(cat "$SHIPPED_SIM_HOLDS/$d" 2>/dev/null || true)"

[ "$failed" -eq 0 ] && echo "ios-sim.sh: all cases pass"
exit "$failed"
