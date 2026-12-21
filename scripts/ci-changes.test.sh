#!/usr/bin/env bash
# Checks which CI jobs ci-changes.sh asks for. CI runs this before it trusts
# the answer, so a mistake there fails CI instead of skipping it.
set -euo pipefail

script=$(dirname "$0")/ci-changes.sh
failed=0

# expect <node> <ios> [path...]
expect() {
	local want="node=$1 ios=$2" got
	shift 2
	got=$(if [ $# -gt 0 ]; then printf '%s\0' "$@"; fi | "$script" 2>/dev/null | paste -sd' ')
	if [ "$got" != "$want" ]; then
		echo "FAIL: [$*] gave $got, want $want" >&2
		failed=1
	fi
}

expect full true
expect none false CLAUDE.md
expect none false .claude/settings.json .claude/hooks/verify.sh .worktreeinclude
expect none false scripts/ci-changes.sh scripts/ci-changes.test.sh
expect none false scripts/ios-sim.test.sh
expect none false scripts/check-personal-paths.sh
expect none false scripts/flag-conflicts.sh
expect none false scripts/report-collisions.sh scripts/report-collisions.test.sh
expect format false .github/workflows/collisions.yml scripts/report-collisions.sh
expect format false .github/workflows/conflicts.yml scripts/flag-conflicts.sh
expect none false ios/README.md
expect none false ios/Shipped/Features/Today/README.md ios/Extensions/Widgets/README.md
expect none false ios/Shared/Lock/CLAUDE.md ios/Extensions/CLAUDE.md CLAUDE.md
expect format false README.md
expect format false worker/README.md "docs/a name with spaces.md"
expect format false .prettierignore
expect format false .gitignore README.md
expect none true ios/Shipped/App.swift
expect none true ios/project.yml ios/README.md
expect none true ios/fastlane/Fastfile ios/Gemfile.lock
expect none true ios/Extensions/Widgets/WidgetsBundle.swift ios/Extensions/Widgets/Info.plist
expect none true ios/ShippedTests/ShippedTests.swift ios/ShippedUITests/LaunchTests.swift
expect none true ios/ShippedUITests/Shipped.storekit ios/Shipped/Shipped.entitlements
expect none true scripts/ios-sim.sh
expect format true ios/simslim.json README.md
expect full false worker/src/index.ts
expect full false worker/package.json README.md
expect full true worker/src/index.ts ios/Shipped/App.swift
expect full true package.json
expect full true pnpm-lock.yaml
expect full true .github/workflows/ci.yml
expect full true scripts/issue-start.sh
expect full true README.MD
expect format false contract/README.md
expect full true contract/fixtures/push-payload/commits.json
expect full true contract/fixtures/github/push.json contract/README.md
expect format false docs/findings/notification-extension.md
expect format false docs/notes.mdx docs/findings/a.png
expect full true notes.mdx
expect full true eslint.config.mjs CLAUDE.md
expect full true ios

[ "$failed" -eq 0 ] && echo "ci-changes.sh: all cases pass"
exit "$failed"
