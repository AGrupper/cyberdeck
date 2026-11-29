#!/usr/bin/env bash
# Repo checks for PLAN.md §1 and §2. Usage: scripts/check.sh [check ...]
set -uo pipefail

CHECKS=(
	validate
	privacy
	neutrality
	no-clash
	install
	kit
	kit-update
	hooks
	links
	out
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

kitdir=harness/claude-code/skills/setup/kit
kitsh=harness/claude-code/skills/setup/scripts/kit.sh

# The manifest and the kit folder agree, and every hook the kit's settings run is a kit file.
check_kit() {
	local rc=0 m=$kitdir/manifest.json bad f
	jq -e '.files | type == "array"' "$m" > /dev/null 2>&1 || { echo "$m isn't valid JSON with a files array"; return 1; }
	bad=$(jq -r '.files[] | select((.mode | IN("copy", "seed", "merge") | not) or (.group | IN("core", "parallel", "github") | not)) | .src' "$m")
	[ -z "$bad" ] || { printf 'bad mode or group: %s\n' $bad; rc=1; }
	bad=$(jq -r '[.files[] | select(.mode != "merge") | .dest] | group_by(.) | map(select(length > 1) | .[0]) | .[]' "$m")
	[ -z "$bad" ] || { printf 'two kit files write %s\n' $bad; rc=1; }
	bad=$(comm -3 <(jq -r '.files[].src' "$m" | sort) <(cd "$kitdir" && find . -type f ! -name manifest.json | sed 's|^\./||' | sort))
	[ -z "$bad" ] || { printf '%s\n' "$bad" | awk '{ if (sub(/^\t/, "")) print "on disk but not in the manifest: " $0; else print "in the manifest but not on disk: " $0 }'; rc=1; }
	for f in "$kitdir"/settings*.json; do
		jq -e 'type == "object"' "$f" > /dev/null 2>&1 || { echo "$f isn't a JSON object"; rc=1; continue; }
		for hook in $(jq -r '.. | .command? // empty' "$f" | grep -o '\.claude/hooks/[A-Za-z0-9._-]*\.sh'); do
			jq -e --arg d "$hook" '.files[] | select(.dest == $d and .mode == "copy")' "$m" > /dev/null ||
				{ echo "$f runs $hook, which no copy-mode kit file writes"; rc=1; }
		done
	done
	for f in $(jq -r '.files[] | select(.dest | startswith(".claude/hooks/")) | .src' "$m"); do
		[ -x "$kitdir/$f" ] || { echo "kit/$f isn't executable"; rc=1; }
	done
	for f in "$kitdir"/agents/*.md; do
		sed -n '2,/^---$/p' "$f" | grep -q '^name: ' && sed -n '2,/^---$/p' "$f" | grep -q '^description: ' ||
			{ echo "$f needs name and description in its frontmatter, or Claude Code skips it"; rc=1; }
	done
	return $rc
}

# PLAN.md 1.8 at the script level: a repo's edit to a kit file shows as a diff and survives apply until confirmed.
check_kit_update() {
	local r=$tmp/kit-update f=.claude/agents/reviewer.md out before
	mkdir -p "$r" && git -C "$r" init -q || return 1
	bash "$kitsh" apply "$r" > /dev/null || { echo "first apply failed"; return 1; }
	out=$(bash "$kitsh" plan "$r")
	grep -qE "^(edited|update|removed) " <<<"$out" && { echo "a fresh install already shows changes:"; echo "$out"; return 1; }
	echo "- an extra line the repo added" >> "$r/$f"
	before=$(cat "$r/$f")
	out=$(bash "$kitsh" plan "$r")
	grep -q "^edited   $f$" <<<"$out" && grep -q '^    -- an extra line the repo added$' <<<"$out" ||
		{ echo "plan didn't show the edit as a diff:"; echo "$out"; return 1; }
	bash "$kitsh" apply "$r" > /dev/null && [ "$(cat "$r/$f")" = "$before" ] || { echo "apply overwrote an edited file without --confirm"; return 1; }
	grep -q "^edited   $f$" <<<"$(bash "$kitsh" plan "$r")" || { echo "after apply, the edit no longer shows as edited"; return 1; }
	bash "$kitsh" apply "$r" --confirm "$f" > /dev/null && cmp -s "$r/$f" "$kitdir/agents/reviewer.md" ||
		{ echo "apply --confirm didn't restore the kit version"; return 1; }
	# A kit update to a file the repo never touched applies without asking.
	f=.claude/agents/log-reader.md
	echo "old kit text" > "$r/$f"
	jq --arg d "$f" --arg h "$( (command -v sha256sum > /dev/null && sha256sum "$r/$f") || shasum -a 256 "$r/$f")" \
		'.files[$d] = ($h | split(" ")[0])' "$r/.claude/cyberdeck.json" > "$r/stamp" && mv "$r/stamp" "$r/.claude/cyberdeck.json"
	grep -q "^update   $f$" <<<"$(bash "$kitsh" plan "$r")" || { echo "an unedited file with a newer kit version didn't show as update"; return 1; }
	bash "$kitsh" apply "$r" > /dev/null && cmp -s "$r/$f" "$kitdir/agents/log-reader.md" || { echo "apply didn't update an unedited file"; return 1; }
	return 0
}

# The kit's hook scripts, fed the JSON Claude Code sends them.
check_hooks() {
	local rc=0 h=$root/$kitdir/hooks r=$tmp/hooks out code
	mkdir -p "$r/src" "$r/.claude" "$r/bin" && git -C "$r" init -q || return 1
	protect() { jq -n --arg p "$1" '{tool_input: {file_path: $p}, cwd: "/"}' | CLAUDE_PROJECT_DIR=$r "$h/protect-paths.sh" '.claude/settings.json' 'src/auth*'; }
	for p in "$r/.claude/settings.json" "$r/.CLAUDE/Settings.json" "$r/src/../.claude/settings.json" "$r/src/auth.ts" "$r/src/auth/new/file.ts"; do
		protect "$p" | grep -q '"permissionDecision": "deny"' || { echo "protect-paths allowed $p"; rc=1; }
	done
	for p in "$r/src/app.ts" "/elsewhere/.claude/settings.json"; do
		[ -z "$(protect "$p")" ] || { echo "protect-paths refused $p"; rc=1; }
	done

	out=$(echo '{}' | CLAUDE_PROJECT_DIR=$r "$h/stop-check.sh" false 2>&1); code=$?
	[ $code -eq 0 ] || { echo "stop-check blocked on a clean tree ($code)"; rc=1; }
	touch "$r/src/app.ts"
	out=$(echo '{}' | CLAUDE_PROJECT_DIR=$r "$h/stop-check.sh" sh -c 'echo planted type error; exit 1' 2>&1); code=$?
	[ $code -eq 2 ] && grep -q 'planted type error' <<<"$out" || { echo "stop-check didn't block a failing check (exit $code): $out"; rc=1; }
	echo '{}' | CLAUDE_PROJECT_DIR=$r "$h/stop-check.sh" true || { echo "stop-check blocked a passing check"; rc=1; }

	printf '#!/bin/sh\necho "$@" > "%s/formatted"\nexit 1\n' "$r" > "$r/bin/fmt" && chmod +x "$r/bin/fmt"
	jq -n --arg p "$r/src/app.ts" '{tool_input: {file_path: $p}}' | CLAUDE_PROJECT_DIR=$r "$h/format-on-edit.sh" "$r/bin/fmt" --write ||
		{ echo "format-on-edit failed when its formatter did"; rc=1; }
	[ "$(cat "$r/formatted" 2> /dev/null)" = "--write $r/src/app.ts" ] || { echo "format-on-edit didn't run the formatter on the file"; rc=1; }
	mkdir -p "$r/.claude/skills/x" && touch "$r/.claude/skills/x/SKILL.md" && rm -f "$r/formatted"
	jq -n --arg p "$r/.claude/skills/x/SKILL.md" '{tool_input: {file_path: $p}}' | CLAUDE_PROJECT_DIR=$r "$h/format-on-edit.sh" "$r/bin/fmt" --write
	[ ! -e "$r/formatted" ] || { echo "format-on-edit formatted a file under .claude/"; rc=1; }

	printf '#!/bin/sh\necho run >> "%s/installs"\n' "$r" > "$r/bin/install" && chmod +x "$r/bin/install"
	start() { echo '{}' | env -u CLAUDE_CODE_REMOTE CLAUDE_PROJECT_DIR=$r TMPDIR=$r "$@" "$h/session-start-cloud.sh" "$r/bin/install"; }
	start > /dev/null
	[ ! -e "$r/installs" ] || { echo "session-start-cloud installed in a local session"; rc=1; }
	out=$(start CLAUDE_CODE_REMOTE=true)
	grep -q '^Installed dependencies' <<<"$out" || { echo "session-start-cloud didn't report its install: $out"; rc=1; }
	start CLAUDE_CODE_REMOTE=true > /dev/null
	[ "$(wc -l < "$r/installs")" -eq 1 ] || { echo "session-start-cloud reinstalled with unchanged lockfiles"; rc=1; }
	return $rc
}

# Every skill links core/workflow.md, and every relative link in the skills, core/ and the kit resolves, anchors included.
check_links() {
	local rc=0 f want
	want=$(realpath core/workflow.md)
	for f in $(tr '\0' '\n' < "$tmp/files" | grep -E '/SKILL\.md$'); do
		local linked=no l
		for l in $(perl -ne 'while (/\]\(([^)#\s]+)/g) { print "$1\n" }' "$f"); do
			[ "$(cd "$(dirname "$f")" && realpath "$l" 2> /dev/null)" = "$want" ] && linked=yes
		done
		[ $linked = yes ] || { echo "$f doesn't link core/workflow.md"; rc=1; }
	done
	tr '\0' '\n' < "$tmp/files" | grep -E '^(core|harness)/.*\.md$' > "$tmp/md"
	while read -r f; do
		perl -ne 'next if /^\s*(```|    )/; while (/\]\(([^)\s]+)\)/g) { print "$1\n" } print "$1\n" if /^\[[^]]+\]:\s*(\S+)/' "$f" |
			grep -vE '^(https?:|mailto:)' | while read -r l; do
				local path=${l%%#*} anchor= target
				[[ $l == *#* ]] && anchor=${l#*#}
				if [ -z "$path" ]; then target=$f; else target=$(dirname "$f")/$path; fi
				if [ ! -e "$target" ]; then echo "$f: broken link $l"; continue; fi
				[ -z "$anchor" ] && continue
				perl -ne 'if (/^#+\s+(.*?)\s*$/) { $s = lc $1; $s =~ s/[^\w\- ]//g; $s =~ s/ /-/g; print "$s\n" }' "$target" |
					grep -qx -- "$anchor" || echo "$f: no heading for #$anchor in $target"
			done
	done < "$tmp/md" > "$tmp/broken"
	[ -s "$tmp/broken" ] && { cat "$tmp/broken"; rc=1; }
	return $rc
}

# PLAN.md §2 "Out": no unattended-work commands or files in the kit or the skills.
check_out() {
	local hits
	hits=$(tr '\0' '\n' < "$tmp/files" | grep -E '^(core/skills|harness/[^/]+/skills)/' | tee "$tmp/scoped" | grep -i -E 'overnight|decisions\.md')
	hits+=$(tr '\n' '\0' < "$tmp/scoped" | xargs -0 grep -I -n -H -i -E '(^|[^[:alnum:]_/.-])/(loop|schedule)([^[:alnum:]_-]|$)|overnight' --)
	[ -z "$hits" ] && return 0
	printf '%s\n' "$hits" | sed 's/^/out of v0.1: /'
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
