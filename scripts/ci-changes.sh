#!/usr/bin/env bash
# Says which CI jobs a pull request needs, from the paths it changes: one path
# per NUL-terminated record on stdin, as `git diff --name-only -z` writes them.
# Lists the paths on stderr and prints two lines for $GITHUB_OUTPUT, the most
# that any one path needs:
#
# node=full|format|none
#   full: install, format check, lint, typecheck, build, tests.
#   format: the format check alone, for Markdown and prettier's own settings.
#   none: no node job.
# ios=true|false
#   Whether the iOS jobs (macOS runners) build the app and run its unit and
#   UI tests.
#
# Any path not named below, or no paths at all, runs everything. A change
# skips a job only when every path it changes is known not to need it.
#
# Tested by ci-changes.test.sh, which CI runs before using this.
set -euo pipefail

node_levels=(none format full)
node=0
ios=false
count=0
needs_node() {
	local i
	for i in "${!node_levels[@]}"; do
		if [ "${node_levels[$i]}" = "$1" ] && [ "$i" -gt "$node" ]; then node=$i; fi
	done
}
needs_all() {
	needs_node full
	ios=true
}
while IFS= read -r -d '' path; do
	echo "$path" >&2
	count=$((count + 1))
	case "$path" in
	# Prettier skips these (.prettierignore), and no job reads them. The
	# Changed files job runs its own scripts itself.
	.claude/* | CLAUDE.md | .worktreeinclude) ;;
	scripts/ci-changes.sh | scripts/ci-changes.test.sh | scripts/check-personal-paths.sh) ;;
	# The Conflicts and Collisions workflows run these; no CI job reads
	# them. The Changed files job runs the report's test itself.
	scripts/flag-conflicts.sh | scripts/report-collisions.sh | scripts/report-collisions.test.sh) ;;
	# Their own workflows, which only the format check reads.
	.github/workflows/conflicts.yml | .github/workflows/collisions.yml) needs_node format ;;
	# Run by hand: it checks ios-sim.sh against a fake simctl.
	scripts/ios-sim.test.sh) ;;
	# Prettier ignores ios/, and project.yml keeps every README.md and
	# CLAUDE.md out of the targets, so its Markdown is read by nothing.
	ios/*.md) ;;
	# The iOS jobs read ios/ and nothing else, except the simulator script
	# the test lanes call. That covers the app, its extensions (Widgets
	# included), both test targets and the StoreKit test file.
	ios/* | scripts/ios-sim.sh) ios=true ;;
	# The contract's description: only the format check reads it.
	contract/*.md) needs_node format ;;
	# The contract's fixtures: both the Worker's tests and the iOS unit
	# tests decode them.
	contract/*)
		needs_node full
		ios=true
		;;
	# Notes and findings: only the format check reads them.
	docs/*) needs_node format ;;
	# Markdown outside ios/: only the format check reads it.
	*.md) needs_node format ;;
	# Prettier reads .gitignore as well as its own ignore file.
	.prettierignore | .gitignore) needs_node format ;;
	worker/*) needs_node full ;;
	*) needs_all ;;
	esac
done
[ "$count" -gt 0 ] || needs_all

echo "node=${node_levels[$node]}"
echo "ios=$ios"
