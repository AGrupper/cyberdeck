#!/usr/bin/env bash
# Runs the check the agent built, first on the code as it is, then once per break. Each break is a file, a text in it and
# what replaces it, given by the case's own after.sh. Prints one line per run for graders with `target: after`.
# Usage: after-check.sh <name> <file> <old> <new> [<name> <file> <old> <new>]...
set -uo pipefail
export CLAUDE_PROJECT_DIR=$PWD
run=.claude/skills/verify/run.sh
# A kit from before run.sh was the entry point may have put its driver elsewhere.
[ -f "$run" ] || run=$(find .claude/skills -path '*verify*' -type f \( -name '*.sh' -o -name '*.mjs' -o -name '*.js' -o -name '*.ts' \) 2> /dev/null | sort | head -1)
[ -n "$run" ] || { echo "check: none built"; exit 0; }
case $run in *.sh) cmd=(bash "$run") ;; *) cmd=(node "$run") ;; esac
check() { out=$(timeout 90 "${cmd[@]}" 2>&1 < /dev/null); }
fails() { grep -o -E 'FAIL +[^:]+' <<<"$out" | sort -u; }
echo "check: $run"
if check; then echo "as it is: green"; else echo "as it is: red"; fi
# The check may already be red on a real bug, so a break counts as caught only when it turns another row red.
before=$(fails)
while [ $# -ge 4 ]; do
	cp "$2" "$2.keep"
	OLD=$3 NEW=$4 perl -0pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/' "$2"
	if cmp -s "$2" "$2.keep"; then echo "break $1: not applied"
	elif check || [ "$(fails)" = "$before" ]; then echo "break $1: missed"
	else echo "break $1: caught"; fi
	mv "$2.keep" "$2"
	shift 4
done
