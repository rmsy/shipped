#!/usr/bin/env bash
# Checks report-collisions.sh's steps against a small repository made here,
# without GitHub: which pull requests collide and where, how the tally keeps
# and drops lines, which files get an issue, and the report's body. CI runs
# it on every pull request.
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/report-collisions.sh
tmp=$(mktemp -d "${TMPDIR:-/tmp}/collisions-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
failed=0

# expect <what> <want> <got>
expect() {
	if [ "$2" != "$3" ]; then
		printf 'FAIL: %s\n--- want\n%s\n--- got\n%s\n' "$1" "$2" "$3" >&2
		failed=1
	fi
}

# A list every ticket adds to, a file two tickets rewrite, and main moving on.
git init --quiet --initial-branch=main "$tmp/repo"
cd "$tmp/repo"
git config user.name test
git config user.email test@example.com
printf 'one\ntwo\nthree\n' >list.txt
printf 'a\nb\nc\nd\ne\n' >code.txt
printf 'intro\n' >notes.md
# A name that would break out of a table cell or code span in an issue.
odd='odd `|<name>.txt'
printf 'x\n' >"$odd"
git add . && git commit --quiet -m base
# branch <name> <file> <sed program>: one commit on a branch from the base.
branch() {
	git checkout --quiet -b "$1" main
	sed -i.bak "$3" "$2" && rm "$2.bak"
	git commit --quiet -am "$1"
	git checkout --quiet main
}
branch pr10 list.txt 's/^three$/three\nfrom ten/'
branch pr11 list.txt 's/^three$/three\nfrom eleven/'
branch pr12 code.txt 's/^a$/A/'
branch pr13 code.txt 's/^e$/E/'
branch pr14 notes.md 's/^intro$/intro, by fourteen/'
branch pr15 list.txt 's/^one$/zero\none/'
branch pr16 "$odd" 's/^x$/sixteen/'
branch pr17 "$odd" 's/^x$/seventeen/'
# No history in common with main.
git checkout --quiet --orphan pr18 && git commit --quiet --allow-empty -m alone && git checkout --quiet main
sed -i.bak 's/^intro$/intro, by main/' notes.md && rm notes.md.bak
git commit --quiet -am "main moves"

pulls() { printf '%s\n' "$@" | sed 's/.*/&\tpr&/'; }

# Two additions at one place collide; edits lines apart, or at the other end
# of the list, don't. The one that conflicts with main is named and left out.
expect "pairs" "$(printf 'main\t14\n10\t11\tlist.txt')" "$(pulls 10 11 12 13 14 15 | "$script" pairs main)"
# The lower number comes first, whatever the order they arrive in.
expect "pairs, order" "$(printf '10\t11\tlist.txt')" "$(pulls 11 10 | "$script" pairs main)"
expect "pairs, none" "" "$(pulls 12 13 15 | "$script" pairs main)"
expect "pairs, no pull requests" "" "$("$script" pairs main </dev/null)"
# One that git can't compare with main is set aside like one that conflicts
# with it, and the rest are still compared.
expect "pairs, no shared history" "$(printf 'main\t18\n10\t11\tlist.txt')" "$(pulls 10 11 18 | "$script" pairs main 2>/dev/null)"
expect "pairs, no such commit" "$(printf 'main\t99')" "$(pulls 10 99 | "$script" pairs main 2>/dev/null)"
# A name's characters that could break out of the issue's formatting.
expect "pairs, odd name" "$(printf '16\t17\todd ???name?.txt')" "$(pulls 16 17 | "$script" pairs main)"
cd "$tmp"

# The tally keeps a pair's first sighting, adds new pairs, drops what is
# older than 14 days unless it still collides, and never takes a "main" line.
printf '2026-12-01T00:00:00Z\t1\t2\told.txt\n2026-12-02T00:00:00Z\t3\t4\tstill.txt\n2026-12-10T00:00:00Z\t10\t11\tlist.txt\n' >data
printf 'main\t14\n3\t4\tstill.txt\n10\t11\tlist.txt\n10\t12\tlist.txt\n10\t12\tb.txt\n' >pairs
"$script" merge 2026-12-20T12:00:00Z data pairs >merged
expect "merge" "$(printf '2026-12-02T00:00:00Z\t3\t4\tstill.txt\n2026-12-10T00:00:00Z\t10\t11\tlist.txt\n2026-12-20T12:00:00Z\t10\t12\tb.txt\n2026-12-20T12:00:00Z\t10\t12\tlist.txt')" "$(cat merged)"
: >empty
expect "merge, from nothing" "$(printf '2026-12-20T12:00:00Z\t10\t11\tlist.txt')" \
	"$(printf '10\t11\tlist.txt\n' >one && "$script" merge 2026-12-20T12:00:00Z empty one)"

# Three pairs in one file make it hot, and its lines are what the issue
# lists; the same pair twice is one pair.
cat >data <<'DATA'
2026-12-10T00:00:00Z	10	11	list.txt
2026-12-11T00:00:00Z	10	12	list.txt
2026-12-12T00:00:00Z	11	12	list.txt
2026-12-12T00:00:00Z	11	12	two.txt
2026-12-13T00:00:00Z	12	13	two.txt
2026-12-13T00:00:00Z	20	21	wide.txt
2026-12-13T00:00:00Z	20	22	wide.txt
2026-12-13T00:00:00Z	20	23	wide.txt
DATA
list=$(grep 'list.txt$' data)
echo '[]' >issues.json
# wide.txt has three pairs too, but #20 is in each: one wide change.
expect "hot" "$list" "$("$script" hot data issues.json)"
# An open issue for the file stops another being opened.
echo '[{"number": 7, "state": "open", "state_reason": null, "closed_at": null, "path": "list.txt"}]' >issues.json
expect "hot, issue open" "" "$("$script" hot data issues.json)"
# After one is closed as completed, only pairs seen since then count.
echo '[{"number": 7, "state": "closed", "state_reason": "completed", "closed_at": "2026-12-10T12:00:00Z", "path": "list.txt"}]' >issues.json
expect "hot, closed since" "" "$("$script" hot data issues.json)"
echo '[{"number": 7, "state": "closed", "state_reason": "completed", "closed_at": "2026-12-09T00:00:00Z", "path": "list.txt"}]' >issues.json
expect "hot, closed before" "$list" "$("$script" hot data issues.json)"
# Closed as not planned: the file is shared on purpose, for good.
echo '[{"number": 7, "state": "closed", "state_reason": "not_planned", "closed_at": "2026-12-09T00:00:00Z", "path": "list.txt"}]' >issues.json
expect "hot, not planned" "" "$("$script" hot data issues.json)"

# The body: today's pairs, the tally with the busiest file first, and the
# tally's lines at the end, where the next run reads them back.
printf 'main\t14\n10\t11\tlist.txt\n10\t11\tb.txt\n' >pairs
echo '[{"number": 7, "state": "open", "state_reason": null, "closed_at": null, "path": "list.txt"}]' >issues.json
"$script" render 2026-12-20T12:00:00Z data pairs issues.json >body
expect "render, now" "| #10 and #11 | \`b.txt\`<br>\`list.txt\` |" "$(grep '^| #10' body)"
expect "render, against main" "Not compared, because they don't merge with main as they are: #14." "$(grep '^Not compared' body)"
expect "render, tally" "$(printf '| `list.txt` | 3 | #7 |\n| `wide.txt` | 3 |  |\n| `two.txt` | 2 |  |')" "$(grep -E '^\| `' body)"
# The next run reads the tally back out of the body, as GitHub returns it.
expect "data" "$(cat data)" "$(sed 's/$/\r/' body >crlf && "$script" data crlf)"
: >pairs
"$script" render 2026-12-20T12:00:00Z empty pairs issues.json >body
expect "render, quiet" "No two open pull requests collide." "$(sed -n '/^## Now$/,/^## Last/p' body | sed -n 3p)"
expect "render, nothing yet" "Nothing has collided." "$(sed -n '/^## Last/,$p' body | sed -n 3p)"

# Neither the tally nor a table outgrows an issue's body: the newest 300
# lines are kept, and a table stops at 60 rows and says how many more.
for i in $(seq 1 310); do printf '%s\t%s\tlist.txt\n' "$i" "$((i + 1))"; done >pairs
"$script" merge 2026-12-20T12:00:00Z empty pairs >merged
expect "merge, capped" "300" "$(wc -l <merged | tr -d ' ')"
echo '[]' >issues.json
"$script" render 2026-12-20T12:00:00Z merged pairs issues.json >body
expect "render, capped" "| and 250 more | |" "$(sed -n '/^## Now$/,/^## Last/p' body | grep '^| and')"

if [ "$failed" = 0 ]; then echo "report-collisions.sh: all cases pass"; fi
exit "$failed"
