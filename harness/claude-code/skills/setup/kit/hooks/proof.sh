#!/usr/bin/env bash
# Runs a test command as proof. Usage: proof.sh <command> [arg...]
# Prints the command's output, then one line the PR quotes as its evidence: `commit <sha> clean` or `commit <sha> dirty`.
# Dirty means the working tree had changes, so the result doesn't belong to any commit. A failing run prints
# `commit <sha> failed` instead, so it can never be quoted as clean proof.
# It fails when the output says no test ran, as a name filter that matches nothing does in most runners,
# so a mistyped one-test command can't come back green. Otherwise it exits with the command's own status.
set -uo pipefail

[ $# -gt 0 ] || { echo "usage: proof.sh <test command> [arg...]" >&2; exit 2; }
# No temp file: the sandbox may refuse the system temp folder.
out=$("$@" 2>&1)
code=$?
[ -z "$out" ] || printf '%s\n' "$out"

# One pattern per runner, each matching only its "nothing ran" output.
none=$(grep -E -m1 -e '^(#|ℹ) tests 0$' \
	-e '^ *Tests +[0-9]+ skipped \([0-9]+\)$' -e 'No test files found' \
	-e '^Tests: +0 total' -e 'No tests found' \
	-e 'no tests ran' -e 'collected 0 items' -e '^=+ [0-9]+ deselected in ' \
	-e '^ *0 passing' -e 'running 0 tests' <<<"$out")
# go test prints one line per package, and a package with no tests is normal in a passing run.
# So go's run is empty only when no package line says a test ran or failed.
if [ -z "$none" ] && grep -q -E $'^(ok|\\?) *\t[^\t]+\t' <<<"$out" &&
	! grep -E $'^(ok *\t|FAIL)' <<<"$out" | grep -q -v -e '\[no tests to run\]' -e '\[no test files\]'; then
	none="go test: no package ran a test"
fi

sha=$(git rev-parse HEAD 2> /dev/null || echo none)
state=clean
[ -z "$(git status --porcelain 2> /dev/null)" ] || state=dirty
if [ -n "$none" ]; then
	echo "proof.sh: no test ran (\"$none\"), so this proves nothing. Check the test name or the filter." >&2
	[ "$code" -ne 0 ] || code=1
fi
[ "$code" -eq 0 ] || state=failed
echo "commit $sha $state"
exit "$code"
