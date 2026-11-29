#!/usr/bin/env bash
# Repo checks for PLAN.md §1. Usage: scripts/check.sh [check ...]
set -uo pipefail

CHECKS=(
	validate
	privacy
	neutrality
	no-clash
	install
	# kit: PLAN.md §2 adds the kit manifest consistency check here.
)

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
root=$PWD
tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT

# Every file git would ship, NUL-separated, without deleted files.
git ls-files -z --cached --others --exclude-standard | while IFS= read -r -d '' f; do
	[ -f "$f" ] && printf '%s\0' "$f"
done > "$tmp/files"
[ -s "$tmp/files" ] || { echo "no files listed; is $root a git checkout?"; exit 2; }

# Prints the headless init event, which comes before any API call. Unset keys keep it from making one.
# The exit status is always 0, since claude dies of SIGPIPE or "Not logged in". Callers test the output.
init_event() {
	(cd "$2" && env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN -u CLAUDE_CODE_OAUTH_TOKEN \
		CLAUDE_CONFIG_DIR="$1" perl -e 'alarm 60; exec @ARGV' \
		claude -p hi --output-format stream-json --verbose --max-turns 1 2>/dev/null | head -1)
	return 0
}

# Installs the plugin into a sandbox once and writes its sorted cyberdeck: menu entries.
plugin_setup() {
	local d="$tmp/plugin"
	[ -f "$d/commands" ] && return 0
	mkdir -p "$d/cfg" "$d/repo" && git -C "$d/repo" init -q || return 1
	if ! (cd "$d/repo" && export CLAUDE_CONFIG_DIR="$d/cfg" &&
		claude plugin marketplace add "$root" --scope local &&
		claude plugin install cyberdeck@cyberdeck --scope local) > "$d/log" 2>&1; then
		cat "$d/log"
		return 1
	fi
	init_event "$d/cfg" "$d/repo" | jq -r '.slash_commands[] | select(startswith("cyberdeck:"))' | sort > "$d/commands"
	return 0
}

check_validate() {
	local out
	out=$(claude plugin validate . --strict 2>&1) && return 0
	printf '%s\n' "$out"
	return 1
}

check_privacy() {
	local rc=0 hits
	hits=$(xargs -0 grep -I -n -H -o -E '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' -- < "$tmp/files" |
		grep -v -i -E '@(example\.com|example\.org|users\.noreply\.github\.com)$|:noreply@anthropic\.com$')
	if [ -n "$hits" ]; then
		printf '%s\n' "$hits" | sed 's/^/email /'
		rc=1
	fi

	{
		[ -f .privacy-patterns ] && cat .privacy-patterns
		printf '%s\n' "${CYBERDECK_PRIVATE_PATTERNS:-}"
	} | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -v -E '^(#|$)' > "$tmp/patterns"
	if [ ! -s "$tmp/patterns" ]; then
		echo "note: no patterns in .privacy-patterns or CYBERDECK_PRIVATE_PATTERNS, so only emails were checked"
		return $rc
	fi
	hits=$(xargs -0 grep -I -n -H -i -F -f "$tmp/patterns" -- < "$tmp/files")
	if [ -n "$hits" ]; then
		printf '%s\n' "$hits" | sed 's/^/private /'
		rc=1
	fi
	return $rc
}

check_neutrality() {
	local bad
	bad=$(tr '\0' '\n' < "$tmp/files" |
		grep -E '^core/(.*/)?(settings\.json|settings\.local\.json|hooks\.json|CLAUDE\.md)$|^core/(.*/)?(hooks|agents|\.claude|\.claude-plugin)/')
	[ -z "$bad" ] && return 0
	printf '%s\n' "$bad" | sed 's|^|Claude Code format under core/: |'
	return 1
}

check_no_clash() {
	local clash
	mkdir -p "$tmp/fresh/cfg" "$tmp/fresh/cwd"
	init_event "$tmp/fresh/cfg" "$tmp/fresh/cwd" | jq -r '(.slash_commands + .terminal_slash_commands)[]' > "$tmp/headless"
	if [ ! -s "$tmp/headless" ]; then
		echo "the headless init event listed no commands, so the probe broke"
		return 1
	fi
	grep -v '^#' scripts/builtin-commands.txt | cat - "$tmp/headless" | sort -u > "$tmp/builtins"

	plugin_setup || return 1
	if [ ! -s "$tmp/plugin/commands" ]; then
		echo "the installed plugin's init event listed no cyberdeck: commands"
		return 1
	fi
	clash=$(sed 's/.*://' "$tmp/plugin/commands" | sort -u | comm -12 "$tmp/builtins" -)
	[ -z "$clash" ] && return 0
	printf '%s\n' "$clash" | sed 's/^/skill name equals a built-in command: /'
	return 1
}

check_install() {
	local want="cyberdeck:brief cyberdeck:learn cyberdeck:make-verify cyberdeck:setup" got
	plugin_setup || return 1
	got=$(paste -s -d ' ' "$tmp/plugin/commands")
	[ "$got" = "$want" ] && return 0
	echo "want: $want"
	echo "got:  $got"
	return 1
}

if [ $# -gt 0 ]; then
	selected=("$@")
else
	selected=("${CHECKS[@]}")
fi
for name in "${selected[@]}"; do
	declare -F "check_${name//-/_}" > /dev/null || { echo "unknown check: $name (have: ${CHECKS[*]})"; exit 2; }
done

failed=0
for name in "${selected[@]}"; do
	if "check_${name//-/_}"; then
		echo "PASS $name"
	else
		echo "FAIL $name"
		failed=1
	fi
done
exit $failed
