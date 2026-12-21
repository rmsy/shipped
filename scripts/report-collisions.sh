#!/usr/bin/env bash
# Reports the files where open pull requests would conflict with each other,
# before either merges, and keeps a tally of them, so a file that tickets
# keep colliding in is noticed and split while it is still cheap.
# Run by .github/workflows/collisions.yml whenever main or a pull request
# moves. It compares text only (`git merge-tree`): it builds nothing, comments
# on no pull request and blocks nothing.
#
# usage: report-collisions.sh
#   Compares every open pull request with every other, then rewrites the one
#   issue labelled "collisions" (creating it the first time):
#     Now           the pairs that collide today, and in which files
#     Last 14 days  each file, by how many pairs have collided in it; a
#                   pair that still collides stays however old it is
#   A file where 3 pairs have collided gets an issue of its own, labelled
#   "hot file", unless:
#     - one pull request is in every pair: that is one wide change, not a
#       file many tickets write to;
#     - an issue for the file is open, or was closed as not planned, which
#       says the file is shared on purpose.
#   After an issue is closed as completed, only later pairs count.
#
#   The tally lives in the report issue itself, in a comment at the end of
#   its body, one line per pair and file: first seen, the two numbers, path.
#
#   Dependabot's pull requests are left out, and so is one that already
#   conflicts with main: flag-conflicts.sh tells its session, and until it
#   is rebased every comparison with it would repeat that conflict. One
#   that git can't merge with main at all (no shared history) is left out
#   the same way.
#
#   A file's name is written into issues, and anyone can open a pull
#   request, so every character of it outside letters, digits, space and
#   ._/+@- is shown as "?".
#
# The steps are also commands of their own, which report-collisions.test.sh
# checks without GitHub:
#   pairs <base>                 "number<TAB>commit" lines on stdin. Prints
#                                "main<TAB>n" for one that doesn't merge
#                                with base, "a<TAB>b<TAB>file" for a pair.
#   data <body>                  The tally's lines, out of the issue's body.
#   merge <now> <data> <pairs>   The tally with today's pairs added, and
#                                without the lines older than the window
#                                whose pair no longer collides.
#   hot <data> <issues.json>     The tally's lines that make a file need a
#                                new issue.
#   render <now> <data> <pairs> <issues.json>
#                                The report issue's body.
# issues.json is the "hot file" issues:
# [{number, state, state_reason, closed_at, path}].
#
# Needs git 2.38, jq, and for the full run gh with GH_TOKEN,
# GITHUB_REPOSITORY and a clone whose origin is the repository.
# COLLISIONS_DRY_RUN=1 prints the body and the issues it would open instead
# of writing them.
set -euo pipefail

base=main
window_days=14
threshold=3
# What keeps the issue's body under GitHub's 65,536 characters: the newest
# tally lines kept, and the most rows either table shows.
max_lines=300
max_rows=60
report_label="collisions"
hot_label="hot file"
data_open="<!-- collision-data"
hot_marker="<!-- hot-file: "

# The files two commits conflict in, one per line; nothing if they merge.
# Fails when git can't compare them, so that a pair is never called clean
# unchecked.
conflicts() {
	local out status=0
	out=$(git -c core.quotePath=false merge-tree --write-tree --name-only --no-messages "$1" "$2" 2>/dev/null) || status=$?
	# A conflict exits 1 and prints the tree, then the files. A commit git
	# can't read also exits 1, but prints nothing there.
	if [ "$status" = 1 ] && [ -n "$out" ]; then
		sed 1d <<<"$out" | LC_ALL=C sed 's/[^A-Za-z0-9 ._/+@-]/?/g'
	elif [ "$status" != 0 ]; then
		echo "couldn't compare $1 and $2" >&2
		return 2
	fi
}

pairs() {
	local base_ref=$1 n ref i j against files
	local -a numbers=() refs=()
	# Lowest number first, so that a pair always reads the same way round.
	while IFS=$'\t' read -r n ref; do
		# One that can't be compared with base is set aside like one that
		# conflicts with it, so that it doesn't stop the report.
		against=$(conflicts "$base_ref" "$ref") || against=unreadable
		if [ -n "$against" ]; then
			printf 'main\t%s\n' "$n"
		else
			numbers+=("$n")
			refs+=("$ref")
		fi
	done < <(sort -n)
	for ((i = 0; i < ${#numbers[@]}; i++)); do
		for ((j = i + 1; j < ${#numbers[@]}; j++)); do
			files=$(conflicts "${refs[$i]}" "${refs[$j]}")
			if [ -n "$files" ]; then
				awk -v a="${numbers[$i]}" -v b="${numbers[$j]}" '{ print a "\t" b "\t" $0 }' <<<"$files"
			fi
		done
	done
}

data() {
	tr -d '\r' <"$1" | sed -n "/^$data_open\$/,/^-->\$/p" | sed '1d;$d'
}

# Shared by the jq programs: a file of tab-separated lines as rows, and the
# pairs of pull requests that a file's rows name.
jq_rows='
	def rows: split("\n") | map(select(length > 0) | split("\t"));
	def pull_pairs: map(.[1:3]) | unique;'

merge() {
	local now=$1 data=$2 pairs=$3
	jq -rn --arg now "$now" --argjson days "$window_days" --argjson max "$max_lines" \
		--rawfile data "$data" --rawfile pairs "$pairs" "$jq_rows"'
		(($now | fromdateiso8601) - $days * 86400 | todateiso8601) as $cutoff
		| ($pairs | rows | map(select(.[0] != "main"))) as $today
		# An old line stays while its pair still collides: dropped and seen
		# again, it would count as new, after an issue closed since.
		| ($data | rows | map(select(.[0] >= $cutoff or (.[1:] as $pair | $today | index([$pair]) != null)))) as $kept
		| $kept + ($today - ($kept | map(.[1:])) | map([$now] + .))
		| sort_by(.[0], (.[1] | tonumber), (.[2] | tonumber), .[3])
		| .[-$max:][] | join("\t")'
}

hot() {
	local data=$1 issues=$2
	jq -rn --argjson threshold "$threshold" --rawfile data "$data" --slurpfile issues "$issues" "$jq_rows"'
		$data | rows | group_by(.[3])[]
		| .[0][3] as $file
		| ($issues[0] | map(select(.path == $file))) as $mine
		| select($mine | any(.state == "open" or .state_reason == "not_planned") | not)
		| ($mine | map(.closed_at) | max // "") as $since
		| map(select(.[0] > $since))
		| select((pull_pairs | length) >= $threshold)
		# The pull requests that are in every pair: there must be none.
		| select(pull_pairs | reduce .[1:][] as $pair (.[0]; . - (. - $pair)) | length == 0)
		| .[] | join("\t")'
}

render() {
	local now=$1 data=$2 pairs=$3 issues=$4
	jq -rn --arg now "$now" --argjson days "$window_days" --argjson threshold "$threshold" \
		--argjson max "$max_rows" --arg data_open "$data_open" \
		--rawfile data "$data" --rawfile pairs "$pairs" --slurpfile issues "$issues" "$jq_rows"'
		$issues[0] as $issues
		| ($pairs | rows) as $all
		| ($all | map(select(.[0] != "main"))) as $now_pairs
		| ($all | map(select(.[0] == "main") | "#" + .[1])) as $against_main
		| ($data | rows) as $tally
		| def code: "`" + . + "`";
		  def capped: if length > $max then .[:$max] + ["| and \(length - $max) more | |"] else . end | .[];
		  def issue($file): $issues | map(select(.path == $file)) | max_by(.number)
		    | if . == null then "" elif .state == "open" then "#\(.number)" else "#\(.number), closed" end;
		[
			"Open pull requests that would conflict with each other, and the files they collide in.",
			"`scripts/report-collisions.sh` rewrites this each time main or a pull request moves.",
			"It compares text only: it builds nothing and blocks nothing.",
			"",
			"## Now",
			"",
			(if ($now_pairs | length) == 0 then "No two open pull requests collide."
			 else
				"Merging one pull request of a pair makes the other need a rebase.",
				"",
				"| Pull requests | Files |",
				"| --- | --- |",
				($now_pairs | group_by(.[0:2]) | map("| #\(.[0][0]) and #\(.[0][1]) | \(map(.[2]) | sort | map(code) | join("<br>")) |") | capped)
			 end),
			(if ($against_main | length) > 0 then "", "Not compared, because they don\u0027t merge with main as they are: \($against_main | join(", "))." else empty end),
			"",
			"## Last \($days) days",
			"",
			(if ($tally | length) == 0 then "Nothing has collided."
			 else
				"A file where \($threshold) pairs have collided gets an issue to split it, or to chain the tickets that change it, unless one pull request is in every pair.",
				"A pair that still collides stays here however old it is.",
				"",
				"| File | Pairs | Issue |",
				"| --- | --- | --- |",
				($tally | group_by(.[3]) | map({file: .[0][3], pairs: (pull_pairs | length)}) | sort_by(-.pairs, .file)
					| map("| \(.file | code) | \(.pairs) | \(issue(.file)) |") | capped)
			 end),
			"",
			"Updated \($now).",
			"",
			$data_open,
			($tally[] | join("\t")),
			"-->"
		] | join("\n")'
}

case "${1:-}" in
pairs | data | merge | hot | render)
	"$@"
	exit
	;;
"") ;;
*)
	echo "usage: $0 [pairs <base> | data <body> | merge <now> <data> <pairs> | hot <data> <issues.json> | render <now> <data> <pairs> <issues.json>]" >&2
	exit 2
	;;
esac

repo=${GITHUB_REPOSITORY:?}
dry=${COLLISIONS_DRY_RUN:-}
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/collisions.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# Main and every open pull request's head, as refs of their own.
# Asked for on its own line, so that a failed call ends the run instead of
# reading as no pull requests.
list=$(gh api "repos/$repo/pulls?state=open&base=$base&per_page=100" \
	--jq '.[] | select(.user.login != "dependabot[bot]") | .number')
numbers=()
if [ -n "$list" ]; then
	mapfile -t numbers <<<"$list"
fi
refspecs=("+refs/heads/$base:refs/collisions/$base")
for n in "${numbers[@]}"; do
	refspecs+=("+refs/pull/$n/head:refs/collisions/$n")
done
git fetch --quiet --no-tags origin "${refspecs[@]}"
for n in "${numbers[@]}"; do
	printf '%s\trefs/collisions/%s\n' "$n" "$n"
done | pairs "refs/collisions/$base" >"$tmp/pairs"
echo "${#numbers[@]} open pull requests, $(grep -cv '^main' "$tmp/pairs" || true) colliding pairs of pull request and file"

# The report issue, open or closed: its body carries the tally.
report=$(gh api -X GET "repos/$repo/issues" -f labels="$report_label" -f state=all -F per_page=100 \
	--jq "[.[] | select(.pull_request == null) | select(.body // \"\" | contains(\"$data_open\"))] | max_by(.number) // empty")
number=$(jq -r '.number // empty' <<<"${report:-null}")
jq -r '.body // ""' <<<"${report:-null}" >"$tmp/old-body"
data "$tmp/old-body" >"$tmp/old"
merge "$now" "$tmp/old" "$tmp/pairs" >"$tmp/data"

# The "hot file" issues, each naming its file in a comment in its body.
hot_issues() {
	gh api -X GET "repos/$repo/issues" -f labels="$hot_label" -f state=all -F per_page=100 \
		--jq "[.[] | select(.pull_request == null) | {number, state, state_reason, closed_at} + (.body // \"\" | capture(\"$hot_marker(?<path>[^\\n]+) -->\"))]" \
		>"$tmp/issues"
}
hot_issues

ensure_label() {
	gh api "repos/$repo/labels/$(jq -rn --arg l "$1" '$l|@uri')" --silent 2>/dev/null ||
		gh api "repos/$repo/labels" -f name="$1" -f color="$2" -f description="$3" --silent
}

hot "$tmp/data" "$tmp/issues" >"$tmp/hot"
while IFS= read -r file; do
	rows=$(awk -F'\t' -v f="$file" '$4 == f { print "| #" $2 " and #" $3 " | " substr($1, 1, 10) " |" }' "$tmp/hot")
	body=$(
		cat <<EOF
$hot_marker$file -->
Open pull requests keep colliding in \`$file\`: $(wc -l <<<"$rows" | tr -d ' ') pairs in the last $window_days days.

| Pull requests | First seen |
| --- | --- |
$rows

Two pull requests that change the same lines conflict, and each merge makes the other rebase.
Split the file so that each ticket writes a file of its own, or chain the tickets that change it (see "Rules that keep parallel agents apart" in \`CLAUDE.md\`).
Close this as completed once that is done: only pairs that collide later count again.
If the file is shared on purpose, close this as not planned, and it isn't filed again.

Filed by \`scripts/report-collisions.sh\`.${number:+ The running list is #$number.}
EOF
	)
	if [ -n "$dry" ]; then
		printf 'would open this issue for %s:\n%s\n\n' "$file" "$body"
	else
		ensure_label "$hot_label" fbca04 "Open pull requests keep colliding in this file."
		gh api "repos/$repo/issues" --silent -f title="Stop pull requests colliding in \`$file\`" \
			-f body="$body" -f "labels[]=$hot_label"
		echo "opened an issue for $file"
	fi
done < <(cut -f4 "$tmp/hot" | sort -u)
if [ -s "$tmp/hot" ] && [ -z "$dry" ]; then
	hot_issues
fi

render "$now" "$tmp/data" "$tmp/pairs" "$tmp/issues" >"$tmp/body"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
	sed "/^$data_open\$/,\$d" "$tmp/body" >>"$GITHUB_STEP_SUMMARY"
fi
if [ -n "$dry" ]; then
	cat "$tmp/body"
elif [ -n "$number" ]; then
	gh api -X PATCH "repos/$repo/issues/$number" --silent -F body=@"$tmp/body"
	echo "updated #$number"
else
	ensure_label "$report_label" 0e8a16 "The running list of files where open pull requests collide."
	gh api "repos/$repo/issues" -f title="Files where open pull requests collide" \
		-F body=@"$tmp/body" -f "labels[]=$report_label" --jq '"opened #\(.number)"'
fi
