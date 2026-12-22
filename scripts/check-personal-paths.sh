#!/usr/bin/env bash
# Fails if any text file names a real user's home folder. A path to one is
# written /Users/YOUR_USER. Reads files only, so CI runs it on every change,
# Markdown included, before anything else.
set -euo pipefail
cd "$(dirname "$0")/.."

# -I skips binary files. -o takes each path by itself, so a placeholder doesn't
# hide a real path on the same line. JSON may write the slash as \/. A name
# starts with anything but punctuation, so a pattern such as this one isn't one.
paths() {
	git grep -noIE "$@" '/Users\\*/[^[:punct:][:space:]][^/[:space:]]*' || [ $? -eq 1 ]
}

# --untracked so that a note not yet added is checked too. It leaves out a
# tracked file that .gitignore matches, which the plain search finds.
matches=$(paths && paths --untracked)
real=$(grep -vE ':/Users\\*/YOUR_USER([^[:alnum:]_-].*)?$' <<<"$matches" | sort -u) || true
if [ -n "$real" ]; then
	echo "$real" >&2
	echo "FAIL  a path names a real user. Use /Users/YOUR_USER." >&2
	exit 1
fi
echo "ok    every path is a placeholder"
