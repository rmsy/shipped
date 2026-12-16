#!/usr/bin/env bash
# Flags the open pull requests that can no longer be merged into main because
# of a conflict, so the session that owns each one finds out and rebases it.
# Run by .github/workflows/conflicts.yml whenever main moves, and on a pull
# request's own pushes so that the label comes off once it is clean again.
#
# usage: flag-conflicts.sh [pull request number...]
#   With no numbers, checks every open pull request against main.
#
# A pull request is conflicted when GitHub can't merge it or can't rebase it
# (Isaac merges with "Rebase and merge", so both matter). A conflicted one gets
# the label below and one comment per head commit: the comment is what wakes
# the session subscribed to it, and a rebase makes a new head, so a later
# conflict is announced again. A clean one loses the label. Being behind main
# without a conflict is not flagged: "Rebase and merge" rebases it on merge.
#
# A conflicted pull request's queued and running workflow runs are cancelled
# too (CI and an on-demand accessibility audit alike): they test code that
# must change, and the rebase starts them again. That frees the scarce macOS
# runners for pull requests that can merge.
#
# Dependabot's pull requests are skipped: it rebases its own on a conflict.
#
# Needs gh with GH_TOKEN, and GITHUB_REPOSITORY. CONFLICTS_PRETEND names one
# pull request to treat as conflicted, to test the comment end to end.
set -euo pipefail

repo=${GITHUB_REPOSITORY:?}
base=main
label="merge conflict"
marker="<!-- flag-conflicts head="
pretend=${CONFLICTS_PRETEND:-}

if [ $# -gt 0 ]; then
	numbers=("$@")
else
	mapfile -t numbers < <(gh api "repos/$repo/pulls?state=open&base=$base&per_page=100" --jq '.[].number')
	# Main has just moved: give GitHub a moment to drop the answers it worked
	# out against the old main before asking again.
	sleep 15
fi

ensure_label() {
	gh api "repos/$repo/labels/$(jq -rn --arg l "$label" '$l|@uri')" --silent 2>/dev/null ||
		gh api "repos/$repo/labels" -f name="$label" -f color=d93f0b \
			-f description="Can't be rebased onto main. The pull request's session rebases it." --silent
}
ensure_label

# Cancels the branch's queued and running workflow runs, this workflow's own
# excepted. Filtered here rather than with the API's status filter, which
# can miss a run that started seconds ago. A run that finishes first refuses
# the cancel; that's fine.
cancel_runs() {
	local branch=$1 id name
	gh api -X GET "repos/$repo/actions/runs" -f branch="$branch" -F per_page=30 \
		--jq '.workflow_runs[] | select(.status != "completed" and .path != ".github/workflows/conflicts.yml") | "\(.id) \(.name)"' |
		while read -r id name; do
			echo "  cancelling run $id ($name)"
			gh api -X POST "repos/$repo/actions/runs/$id/cancel" --silent || true
		done || echo "  couldn't list the runs on $branch"
}

# GitHub works out mergeability in the background after main moves, and
# reports null until it has: asking starts it, so ask until it answers.
pull() {
	local n=$1 json
	for _ in $(seq 1 20); do
		json=$(gh api "repos/$repo/pulls/$n")
		if [ "$(jq -r '.state' <<<"$json")" != open ] || [ "$(jq -r '.mergeable' <<<"$json")" != null ]; then
			echo "$json"
			return
		fi
		sleep 3
	done
	echo "$json"
}

for n in "${numbers[@]}"; do
	json=$(pull "$n")
	# map(tostring) writes null as "null": read would merge empty fields.
	read -r state author head branch mergeable rebaseable has_label < <(jq -r --arg l "$label" \
		'[.state, .user.login, .head.sha, .head.ref, .mergeable, .rebaseable, ([.labels[].name] | index($l) != null)] | map(tostring) | @tsv' <<<"$json")
	if [ "$state" != open ] || [ "$author" = "dependabot[bot]" ]; then
		continue
	fi
	if [ "$n" = "$pretend" ]; then
		mergeable=false
	fi

	if [ "$mergeable" = null ]; then
		echo "#$n: GitHub hasn't worked out whether it conflicts; skipped"
	elif [ "$mergeable" = false ] || [ "$rebaseable" = false ]; then
		echo "#$n: conflicts with $base at head $head"
		if [ "$has_label" = false ]; then
			gh api "repos/$repo/issues/$n/labels" -f "labels[]=$label" --silent
		fi
		cancel_runs "$branch"
		already=$(gh api "repos/$repo/issues/$n/comments?per_page=100" \
			--jq "[.[] | select(.body | contains(\"$marker$head \"))] | length")
		if [ "$already" = 0 ]; then
			main_sha=$(gh api "repos/$repo/commits/$base" --jq .sha)
			gh api "repos/$repo/issues/$n/comments" --silent -f body="$(
				cat <<EOF
$marker$head -->
**Merge conflict with \`$base\`.** This branch can no longer be rebased onto \`$base\` (now ${main_sha:0:7}), so it can't be merged.

To the session that owns this pull request: rebase onto \`origin/$base\` now, without waiting to be asked. Resolve the conflicts, verify again, push with \`--force-with-lease\` and get CI green. Never merge \`$base\` in. If a conflict's resolution isn't obvious, abort the rebase and say so in your thread.

The "$label" label comes off by itself once the branch is clean.
EOF
			)"
		fi
	else
		echo "#$n: no conflict"
		if [ "$has_label" = true ]; then
			gh api -X DELETE "repos/$repo/issues/$n/labels/$(jq -rn --arg l "$label" '$l|@uri')" --silent
		fi
	fi
done
