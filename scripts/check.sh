#!/usr/bin/env bash
# Repo checks for docs/history.md §1, §2 and §3. Usage: scripts/check.sh [check ...]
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
	guard
	wait
	workflows
	kit-text
	links
	out
	evals
	blinding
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

# claude.ai refuses a plugin whose files hold more than one plugin.json ("Zip must contain exactly one plugin.json"),
# and `claude plugin validate` doesn't check that.
check_validate() {
	local out n
	n=$(git ls-files | grep -c -E '(^|/)plugin\.json$')
	[ "$n" -eq 1 ] || { echo "the repo tracks $n plugin.json files, and claude.ai takes exactly one:"; git ls-files | grep -E '(^|/)plugin\.json$'; return 1; }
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
	local want="cyberdeck:brief cyberdeck:learn cyberdeck:setup" got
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
	bad=$(jq -r '.files[] | select((.mode | IN("copy", "seed", "merge") | not) or (.group | IN("core", "github", "release") | not)) | .src' "$m")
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
	# apply copies copy-mode files as they are, so a placeholder in one would reach the repo unfilled.
	for f in $(jq -r '.files[] | select(.mode == "copy") | .src' "$m"); do
		grep -q '__[A-Z_]*__' "$kitdir/$f" && { echo "kit/$f is copy-mode but has a placeholder: $(grep -o '__[A-Z_]*__' "$kitdir/$f" | sort -u | paste -s -d ' ' -)"; rc=1; }
	done
	# A job that can write keeps its pushes on the Claude app's token. A checkout that persists its own token
	# makes git push as github-actions[bot], and GitHub then holds the push's CI for approval.
	for f in "$kitdir"/workflows/*.yml; do
		ruby -ryaml -e 'YAML.load_file(ARGV[0])["jobs"].each { |name, job|
			next unless (job["permissions"] || {})["contents"] == "write"
			(job["steps"] || []).each { |s|
				next unless s["uses"].to_s.start_with?("actions/checkout")
				puts "#{name}" unless (s["with"] || {})["persist-credentials"] == false } }' "$f" |
			while read -r job; do echo "kit/workflows/${f##*/}: job $job can write, and its checkout keeps persist-credentials"; done | grep . && rc=1
	done
	# GitHub's git endpoint refuses a bearer header ("could not read Username"); the job token goes as basic auth.
	grep -n -i 'AUTHORIZATION: bearer' "$kitdir"/workflows/*.yml | sed 's/^/a kit workflow sends git a bearer token, which GitHub refuses: /' | grep . && rc=1
	# On pull_request_target the action's OIDC trade for the Claude app's token fails, so it needs the job's own token.
	for f in "$kitdir"/workflows/*.yml; do
		ruby -ryaml -e 'w = YAML.load_file(ARGV[0]); on = w["on"] || w[true]
			exit unless on.is_a?(Hash) && on.key?("pull_request_target")
			w["jobs"].each { |name, job| (job["steps"] || []).each { |s|
				next unless s["uses"].to_s.start_with?("anthropics/claude-code-action")
				puts name if (s["with"] || {})["github_token"].to_s.empty? } }' "$f" |
			while read -r job; do echo "kit/workflows/${f##*/}: job $job runs the Claude action on pull_request_target with no github_token"; done | grep . && rc=1
	done
	for f in $(jq -r '.files[] | select(.dest | startswith(".claude/hooks/")) | .src' "$m"); do
		[ -x "$kitdir/$f" ] || { echo "kit/$f isn't executable"; rc=1; }
	done
	return $rc
}

# docs/history.md 1.8 at the script level: a repo's edit to a kit file shows as a diff and survives apply until confirmed.
check_kit_update() {
	local r=$tmp/kit-update f=.claude/hooks/format-on-edit.sh out before
	mkdir -p "$r" && git -C "$r" init -q || return 1
	bash "$kitsh" apply "$r" > /dev/null || { echo "first apply failed"; return 1; }
	# A copy-mode file an earlier kit wrote and this kit no longer ships is retired: deleted when unedited, kept when edited.
	local old=.claude/hooks/old-guard.sh kept=.claude/hooks/old-edited.sh tmpstamp
	echo old > "$r/$old" && echo mine > "$r/$kept"
	tmpstamp=$(jq --arg a "$old" --arg ha "$({ { command -v sha256sum > /dev/null && sha256sum "$r/$old"; } || shasum -a 256 "$r/$old"; } | cut -d' ' -f1)" --arg b "$kept" '.files += {($a): $ha, ($b): "0000"}' "$r/.claude/cyberdeck.json")
	echo "$tmpstamp" > "$r/.claude/cyberdeck.json"
	grep -q "^retired  $old$" <<<"$(bash "$kitsh" plan "$r")" || { echo "plan doesn't list a retired kit file"; return 1; }
	out=$(bash "$kitsh" apply "$r")
	[ ! -e "$r/$old" ] && grep -q "^retired  $old" <<<"$out" || { echo "apply didn't delete an unedited retired kit file: $out"; return 1; }
	[ -e "$r/$kept" ] && grep -q "^kept     $kept" <<<"$out" || { echo "apply deleted, or didn't name, an edited retired kit file: $out"; return 1; }
	jq -e --arg a "$old" --arg b "$kept" '.files | has($a) or has($b) | not' "$r/.claude/cyberdeck.json" > /dev/null || { echo "the stamp still lists retired files"; return 1; }
	# An unedited retired hook the repo's settings still run is kept, so the upgrade can't break those settings.
	echo old > "$r/$old" && cp "$r/.claude/settings.json" "$tmp/settings.keep" 2> /dev/null
	echo '{"hooks":{"PreToolUse":[{"hooks":[{"command":"$CLAUDE_PROJECT_DIR/'"$old"'"}]}]}}' > "$r/.claude/settings.json"
	tmpstamp=$(jq --arg a "$old" --arg ha "$({ { command -v sha256sum > /dev/null && sha256sum "$r/$old"; } || shasum -a 256 "$r/$old"; } | cut -d' ' -f1)" '.files += {($a): $ha}' "$r/.claude/cyberdeck.json")
	echo "$tmpstamp" > "$r/.claude/cyberdeck.json"
	out=$(bash "$kitsh" apply "$r")
	[ -e "$r/$old" ] && grep -q "^kept     $old" <<<"$out" || { echo "apply retired a hook the repo's settings still run: $out"; return 1; }
	rm -f "$r/.claude/settings.json"; [ -f "$tmp/settings.keep" ] && mv "$tmp/settings.keep" "$r/.claude/settings.json"
	out=$(bash "$kitsh" apply "$r")
	[ ! -e "$r/$old" ] && grep -q "^retired  $old" <<<"$out" || { echo "once the settings no longer named it, apply didn't retire it: $out"; return 1; }
	rm "$r/$kept"
	out=$(bash "$kitsh" plan "$r")
	grep -qE "^(edited|update|removed) " <<<"$out" && { echo "a fresh install already shows changes:"; echo "$out"; return 1; }
	echo "- an extra line the repo added" >> "$r/$f"
	before=$(cat "$r/$f")
	out=$(bash "$kitsh" plan "$r")
	grep -q "^edited   $f$" <<<"$out" && grep -q '^    -- an extra line the repo added$' <<<"$out" ||
		{ echo "plan didn't show the edit as a diff:"; echo "$out"; return 1; }
	bash "$kitsh" apply "$r" > /dev/null && [ "$(cat "$r/$f")" = "$before" ] || { echo "apply overwrote an edited file without --confirm"; return 1; }
	grep -q "^edited   $f$" <<<"$(bash "$kitsh" plan "$r")" || { echo "after apply, the edit no longer shows as edited"; return 1; }
	bash "$kitsh" apply "$r" --confirm "$f" > /dev/null && cmp -s "$r/$f" "$kitdir/hooks/format-on-edit.sh" ||
		{ echo "apply --confirm didn't restore the kit version"; return 1; }
	# A kit update to a file the repo never touched applies without asking.
	f=.claude/hooks/stop-check.sh
	echo "old kit text" > "$r/$f"
	jq --arg d "$f" --arg h "$( (command -v sha256sum > /dev/null && sha256sum "$r/$f") || shasum -a 256 "$r/$f")" \
		'.files[$d] = ($h | split(" ")[0])' "$r/.claude/cyberdeck.json" > "$r/stamp" && mv "$r/stamp" "$r/.claude/cyberdeck.json"
	grep -q "^update   $f$" <<<"$(bash "$kitsh" plan "$r")" || { echo "an unedited file with a newer kit version didn't show as update"; return 1; }
	bash "$kitsh" apply "$r" > /dev/null && cmp -s "$r/$f" "$kitdir/hooks/stop-check.sh" || { echo "apply didn't update an unedited file"; return 1; }
	# The @claude workflow goes in by hand, and only once setup has filled its install step.
	f=.github/workflows/claude.yml
	bash "$kitsh" put "$r" "$f" "$kitdir/workflows/claude.yml" > /dev/null 2>&1 && { echo "put installed $f with its __INSTALL__ unfilled"; return 1; }
	sed 's/__INSTALL__/npm ci/' "$kitdir/workflows/claude.yml" > "$r/claude.yml"
	bash "$kitsh" put "$r" "$f" "$r/claude.yml" > /dev/null && grep -q 'run: npm ci$' "$r/$f" || { echo "put didn't install a filled $f"; return 1; }
	# A repo with no formatter gets no format hook, and later runs remember that.
	local r2=$tmp/kit-skip f=.claude/hooks/format-on-edit.sh
	mkdir -p "$r2" && git -C "$r2" init -q || return 1
	bash "$kitsh" apply "$r2" --skip "$f" > /dev/null 2>&1 || { echo "apply --skip $f failed"; return 1; }
	[ ! -e "$r2/$f" ] || { echo "apply --skip still wrote $f"; return 1; }
	bash "$kitsh" apply "$r2" > /dev/null && [ ! -e "$r2/$f" ] || { echo "a later apply wrote the skipped $f"; return 1; }
	grep -q "^skipped  $f$" <<<"$(bash "$kitsh" plan "$r2")" || { echo "plan doesn't show $f as skipped"; return 1; }
	bash "$kitsh" apply "$r2" --skip CLAUDE.md > /dev/null 2>&1 && { echo "apply took --skip for a merge-mode file"; return 1; }
	return 0
}

# The kit's hook scripts, fed the JSON Claude Code sends them.
check_hooks() {
	local rc=0 h=$root/$kitdir/hooks r=$tmp/hooks out code
	mkdir -p "$r/src" "$r/.claude" "$r/bin" && git -C "$r" init -q || return 1
	protect() { jq -n --arg p "$1" '{tool_input: {file_path: $p}, cwd: "/"}' | CLAUDE_PROJECT_DIR=$r "$h/protect-paths.sh" '.claude/settings.json' 'src/auth*'; }
	local lower; lower=$(tr '[:upper:]' '[:lower:]' <<<"$r")
	touch "$r/src/auth.ts" && ln -sf auth.ts "$r/src/notes.ts" && ln -sf ../src/notes.ts "$r/.claude/link.ts"
	# h/.. is .claude to the OS, and $r to a text collapse. A chain longer than the hook follows ends at auth.ts.
	mkdir -p "$r/.claude/hooks" && ln -sfn .claude/hooks "$r/h" && ln -sf src/auth.ts "$r/c9"
	local i; for i in 8 7 6 5 4 3 2 1; do ln -sf "c$((i + 1))" "$r/c$i"; done
	local denied=("$r/.claude/settings.json" "$r/.CLAUDE/Settings.json" "$r/src/../.claude/settings.json" "$r/src/auth.ts" "$r/src/auth/new/file.ts" "$r/missing/../src/auth.ts" "$r/src/notes.ts" "$r/.claude/link.ts"
		"$r/x"$'\n'"/../src/auth.ts" "$r/h/../settings.json" "$r/c1")
	# A root spelled in another case is the same folder on a case-insensitive disk, such as macOS's default.
	[ "$lower" != "$r" ] && [ -d "$lower" ] && denied+=("$lower/src/auth.ts")
	for p in "${denied[@]}"; do
		protect "$p" | grep -q '"permissionDecision": "deny"' || { echo "protect-paths allowed $p"; rc=1; }
	done
	# The file tools read a relative path from the session's folder, and ~ as the home folder.
	for p in "../.claude/settings.json" "~/.claude/settings.json"; do
		jq -n --arg p "$p" --arg c "$r/src" '{tool_input: {file_path: $p}, cwd: $c}' | HOME=$r CLAUDE_PROJECT_DIR=$r "$h/protect-paths.sh" '.claude/settings.json' |
			grep -q '"permissionDecision": "deny"' || { echo "protect-paths allowed $p from $r/src"; rc=1; }
	done
	rm -f "$r/src/auth.ts" "$r/src/notes.ts" "$r/.claude/link.ts" "$r/h" "$r"/c[1-9]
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
	[ ! -e "$r/installs" ] || { echo "session-start-cloud installed in the main checkout of a local session"; rc=1; }
	out=$(start CLAUDE_CODE_REMOTE=true)
	grep -q '^Installed dependencies' <<<"$out" || { echo "session-start-cloud didn't report its install: $out"; rc=1; }
	start CLAUDE_CODE_REMOTE=true > /dev/null
	[ "$(wc -l < "$r/installs")" -eq 1 ] || { echo "session-start-cloud reinstalled with unchanged lockfiles"; rc=1; }
	# A `claude -w` worktree sits inside the main checkout, so without its own install it borrows the parent's packages.
	local g=(git -C "$r" -c user.name=c -c user.email=c@c -c commit.gpgsign=false -c core.hooksPath=/dev/null) wt=$r/.claude/worktrees/wt
	wstart() { echo '{}' | env -u CLAUDE_CODE_REMOTE CLAUDE_PROJECT_DIR=$1 TMPDIR=$r "$h/session-start-cloud.sh" "$r/bin/install"; }
	"${g[@]}" commit -q --allow-empty -m init && "${g[@]}" worktree add -q "$wt" 2> /dev/null && "${g[@]}" worktree add -q "$r/hand" 2> /dev/null ||
		{ echo "couldn't make the test worktrees"; rc=1; }
	wstart "$r/hand" > /dev/null
	[ "$(wc -l < "$r/installs")" -eq 1 ] || { echo "session-start-cloud installed in a worktree made by hand"; rc=1; }
	out=$(wstart "$wt")
	grep -q '^Installed dependencies' <<<"$out" && [ "$(wc -l < "$r/installs")" -eq 2 ] ||
		{ echo "session-start-cloud didn't install in a claude -w worktree: $out"; rc=1; }
	wstart "$wt" > /dev/null
	[ "$(wc -l < "$r/installs")" -eq 2 ] || { echo "session-start-cloud reinstalled in a worktree with unchanged lockfiles"; rc=1; }
	# A worktree removed and made again at the same path starts with no packages, so the last install doesn't count.
	"${g[@]}" worktree remove --force "$wt" && "${g[@]}" worktree add -q "$wt" 2> /dev/null
	out=$(wstart "$wt")
	[ "$(wc -l < "$r/installs")" -eq 3 ] || { echo "session-start-cloud skipped the install in a remade worktree: $out"; rc=1; }
	# A second session starting while the first still installs leaves the install alone, unless the lock is stale.
	local marker
	marker=$(ls "$(git -C "$wt" rev-parse --absolute-git-dir)"/cyberdeck-install-*) && rm "$marker" && mkdir "$marker.lock"
	out=$(wstart "$wt")
	grep -q '^Another session is installing' <<<"$out" && [ "$(wc -l < "$r/installs")" -eq 3 ] ||
		{ echo "session-start-cloud installed while another session held the lock: $out"; rc=1; }
	touch -t 202001010000 "$marker.lock"
	wstart "$wt" > /dev/null
	[ "$(wc -l < "$r/installs")" -eq 4 ] && [ ! -e "$marker.lock" ] || { echo "session-start-cloud kept a stale lock"; rc=1; }

	# A session started in the main checkout that works in a worktree inside it: the worktree's copy of a protected file
	# is protected, and the Stop check covers the worktree the session edited, which the main checkout's status can't see.
	wprotect() { jq -n --arg p "$1" --arg s "$2" '{tool_input: {file_path: $p}, cwd: "/", session_id: $s}' |
		TMPDIR=$tmp CLAUDE_PROJECT_DIR=$r "$h/protect-paths.sh" '.claude/settings.json' 'src/auth*'; }
	for p in "$wt/src/auth.ts" "$wt/.claude/settings.json" "$r/.claude/worktrees/WT/src/auth/x.ts"; do
		wprotect "$p" wt-a | grep -q '"permissionDecision": "deny"' || { echo "protect-paths allowed $p in a worktree inside the project"; rc=1; }
	done
	[ -z "$(wprotect "$wt/src/app.ts" wt-a)" ] || { echo "protect-paths refused an ordinary file in a worktree"; rc=1; }
	local gc=(-c user.name=c -c user.email=c@c -c commit.gpgsign=false -c core.hooksPath=/dev/null)
	echo .claude/worktrees/ >> "$r/.git/info/exclude"
	git -C "$r" "${gc[@]}" add -A > /dev/null 2>&1 && git -C "$r" "${gc[@]}" commit -q -m main-clean > /dev/null 2>&1
	[ -z "$(git -C "$r" status --porcelain)" ] || { echo "couldn't clean the test project"; rc=1; }
	echo a > "$wt/tracked.txt" && git -C "$wt" "${gc[@]}" add tracked.txt && git -C "$wt" "${gc[@]}" commit -q -m t && echo b > "$wt/tracked.txt"
	wstop() { echo "{\"session_id\": \"$1\"}" | TMPDIR=$tmp CLAUDE_PROJECT_DIR=$r "$h/stop-check.sh" sh -c 'echo planted type error; exit 1' 2>&1; }
	out=$(wstop wt-a); code=$?
	[ $code -eq 2 ] && grep -q "planted type error" <<<"$out" && grep -q "in .*/.claude/worktrees/wt," <<<"$out" ||
		{ echo "stop-check didn't block on a failing check in a worktree the session edited (exit $code): $out"; rc=1; }
	out=$(wstop wt-b) || { echo "stop-check blocked on a worktree another session edited: $out"; rc=1; }
	# A worktree changed only through Bash: the session's shell is in it.
	out=$(jq -n --arg c "$wt" '{session_id: "wt-c", cwd: $c}' | TMPDIR=$tmp CLAUDE_PROJECT_DIR=$r "$h/stop-check.sh" sh -c 'echo planted type error; exit 1' 2>&1); code=$?
	[ $code -eq 2 ] && grep -q "in .*/.claude/worktrees/wt," <<<"$out" || { echo "stop-check missed the worktree the shell is in (exit $code): $out"; rc=1; }
	# Each guard path the sandbox blocks in the project is blocked in a worktree inside it too.
	local miss
	miss=$(jq -r '.sandbox.filesystem.denyWrite as $d | $d[] | select(startswith("./") and (startswith("./.git/") | not) and (startswith("./.claude/worktrees/") | not))
		| select(("./.claude/worktrees/*/" + .[2:]) as $w | $d | index($w) | not)' "$root/$kitdir/settings.json")
	[ -z "$miss" ] || { echo "the kit's sandbox blocks these only in the main checkout, not in its worktrees: $miss"; rc=1; }
	return $rc
}

# The push guard (pre-push.sh, push-guard.sh), the kit's deny rules and the proof line (proof.sh), against throwaway repos and
# a throwaway bare remote. Never a real remote.
check_guard() {
	local rc=0 h=$root/$kitdir/hooks d=$tmp/guard out code
	local g=(-c user.name=c -c user.email=c@example.com -c commit.gpgsign=false -c init.defaultBranch=main)
	mkdir -p "$d" && git "${g[@]}" init -q --bare "$d/remote.git" && git "${g[@]}" clone -q "$d/remote.git" "$d/work" 2> /dev/null || { echo "couldn't make the test repos"; return 1; }
	mkdir -p "$d/work/.claude/hooks" && cp "$h"/pre-push.sh "$h"/push-guard.sh "$d/work/.claude/hooks/" && echo .claude >> "$d/work/.git/info/exclude"
	git_w() { CLAUDECODE=1 git -C "$d/work" "${g[@]}" "$@"; }
	git_w commit -q --allow-empty -m one && git_w push -q origin main 2> /dev/null
	out=$(echo '{}' | CLAUDE_PROJECT_DIR=$d/work "$d/work/.claude/hooks/push-guard.sh")
	git --git-dir="$d/remote.git" symbolic-ref HEAD refs/heads/main && git -C "$d/work" remote set-head origin -d && echo '{}' | CLAUDE_PROJECT_DIR=$d/work "$h/push-guard.sh" > /dev/null
	[ "$(git -C "$d/work" symbolic-ref -q --short refs/remotes/origin/HEAD)" = origin/main ] || { echo "push-guard didn't record the remote's default branch, so /security-review can't run in the cloud"; rc=1; }
	cmp -s "$h/pre-push.sh" "$d/work/.git/hooks/pre-push" || { echo "push-guard didn't install the pre-push hook: $out"; return 1; }
	# The pre-push hook, with git itself sending the refs.
	refused() { git_w "$@" > "$tmp/push.log" 2>&1 && { echo "the pre-push hook allowed: git $*"; rc=1; }
		grep -q 'cyberdeck push guard: refused' "$tmp/push.log" || { echo "git $* failed, but not by the guard: $(tail -2 "$tmp/push.log")"; rc=1; }; }
	git_w commit -q --allow-empty -m two
	refused push origin main
	git_w switch -q -c task && git_w commit -q --allow-empty -m three
	git_w push -q origin task 2> "$tmp/push.log" || { echo "the pre-push hook refused the task branch: $(cat "$tmp/push.log")"; rc=1; }
	refused push origin HEAD:main
	refused push origin task:main
	refused push origin task:other
	refused push origin --delete task
	git_w tag v9 && refused push origin v9
	git_w commit -q --amend --allow-empty -m three-again
	refused push origin +task
	refused push --force origin task
	git_w branch -q --set-upstream-to=origin/main && refused -c push.default=upstream push
	git_w reset -q --hard origin/task
	# A detached HEAD, as on a CI checkout of a PR, may push to a task branch by name, never to main.
	git_w switch -q --detach && git_w commit -q --allow-empty -m four
	git_w push -q origin HEAD:refs/heads/task 2> "$tmp/push.log" || { echo "the pre-push hook refused a detached push to the task branch: $(cat "$tmp/push.log")"; rc=1; }
	refused push origin HEAD:refs/heads/main
	git_w switch -q task && git_w reset -q --hard origin/task
	# Outside Claude Code the hook stands aside, so the owner's own pushes and tags from any checkout go through.
	git_w tag v8 && env -u CLAUDECODE git -C "$d/work" "${g[@]}" push -q origin v8 2> "$tmp/push.log" ||
		{ echo "the pre-push hook refused the owner's own tag push, outside Claude Code: $(cat "$tmp/push.log")"; rc=1; }

	# A push that changes a protected file is refused however it was edited, unless setup wrote it (the stamp has its hash).
	# The owner's own edit on the PR branch, a merge of main and a new file don't count.
	owner() { env -u CLAUDECODE git -C "$d/work" "${g[@]}" "$@"; }
	locked() { git_w push origin HEAD > "$tmp/push.log" 2>&1 && { echo "the pre-push hook allowed $1"; rc=1; }
		grep -q "changes protected files: $2\$" "$tmp/push.log" || { echo "$1: not refused for $2: $(tail -2 "$tmp/push.log")"; rc=1; }; }
	passes() { git_w push -q origin HEAD > "$tmp/push.log" 2>&1 || { echo "the pre-push hook refused $1: $(cat "$tmp/push.log")"; rc=1; }; }
	hash() { { sha256sum "$1" 2> /dev/null || shasum -a 256 "$1"; } | cut -d' ' -f1; }
	: > "$d/work/.git/info/exclude" && mkdir -p "$d/work/src/auth"
	jq '(.hooks.PreToolUse[0].hooks[0].command) |= sub("__PROTECTED__"; "'"'"'src/auth*'"'"'")' "$root/$kitdir/settings.json" > "$d/work/.claude/settings.json"
	echo '{"files": {}}' > "$d/work/.claude/cyberdeck.json"; echo a > "$d/work/src/auth/login.ts"; echo a > "$d/work/src/app.ts"
	owner switch -q main && owner add -A && owner commit -q -m kit && owner push -q origin main
	git_w switch -q -c lock-a && echo b > "$d/work/src/auth/login.ts" && git_w commit -q -a -m x
	locked "an edit to a protected file" src/auth/login.ts
	git_w switch -q -c lock-b main && git_w rm -q .claude/hooks/pre-push.sh && git_w commit -q -m x
	locked "a deleted hook" .claude/hooks/pre-push.sh
	git_w switch -q -c lock-c main && echo b > "$d/work/src/app.ts" && echo n > "$d/work/src/auth/new.ts" && git_w add -A && git_w commit -q -m x
	passes "an ordinary edit and a new file"
	owner switch -q -C owner-edit origin/lock-c && echo c > "$d/work/src/auth/login.ts" && owner commit -q -a -m o && owner push -q origin HEAD:lock-c && owner fetch -q
	git_w switch -q lock-c && git_w merge -q --ff-only origin/lock-c && echo c > "$d/work/src/app.ts" && git_w commit -q -a -m x
	passes "a push on top of the owner's own edit"
	owner switch -q main && echo d > "$d/work/src/auth/login.ts" && owner commit -q -a -m m && owner push -q origin main
	git_w switch -q -c lock-d main~1 && echo e > "$d/work/src/app.ts" && git_w commit -q -a -m x && passes "a first push" && git_w merge -q -m m main
	passes "a merge of main"
	git_w switch -q -c lock-e main && jq '.x = 1' "$d/work/.claude/settings.json" > "$tmp/s.json" && cp "$tmp/s.json" "$d/work/.claude/settings.json"
	jq -n --arg h "$(hash "$tmp/s.json")" '{files: {}, merged: {".claude/settings.json": $h}}' > "$d/work/.claude/cyberdeck.json" && git_w commit -q -a -m x
	passes "a settings file setup wrote"
	refused push origin HEAD:live; git_w switch -q -c live && refused push origin HEAD
	# A mode change keeps the content, so the stamp alone would let it through.
	git_w switch -q -c lock-f main && jq -n --arg h "$(hash "$d/work/.claude/hooks/pre-push.sh")" '{files: {".claude/hooks/pre-push.sh": $h}}' > "$d/work/.claude/cyberdeck.json"
	git_w update-index --chmod=-x .claude/hooks/pre-push.sh && git_w commit -q -m x .claude/cyberdeck.json --include > /dev/null; git_w ls-tree HEAD .claude/hooks/pre-push.sh | grep -q ^100644 || { echo "the mode test didn't change the mode"; rc=1; }
	git_w checkout -q -f; locked "a hook made non-executable" .claude/hooks/pre-push.sh
	# It must refuse, not pass, when it can't compare: a push by URL, and no copy of the default branch.
	git_w switch -q -f -c lock-g main && echo b > "$d/work/src/auth/login.ts" && git_w commit -q -a -m x
	git_w push "$d/remote.git" HEAD > "$tmp/push.log" 2>&1 && { echo "the pre-push hook allowed a protected change pushed by URL"; rc=1; }
	grep -q 'protected files: src/auth/login.ts' "$tmp/push.log" || { echo "a push by URL wasn't checked: $(tail -2 "$tmp/push.log")"; rc=1; }
	git clone -q --depth 1 --single-branch --branch lock-c "file://$d/remote.git" "$d/shallow" 2> /dev/null; cp "$h/pre-push.sh" "$d/shallow/.git/hooks/pre-push"
	(cd "$d/shallow" && git switch -q -c lock-h && echo z > src/auth/login.ts && git "${g[@]}" commit -q -a -m x && CLAUDECODE=1 git push origin HEAD) > "$tmp/push.log" 2>&1 && { echo "the pre-push hook allowed a push it couldn't check"; rc=1; }
	grep -q "can't check the protected files" "$tmp/push.log" || { echo "a push it couldn't check wasn't refused for that: $(tail -2 "$tmp/push.log")"; rc=1; }
	owner switch -q task

	# A clone that push-guard.sh guarded can't push its main either, and a repo's own pre-push hook is left alone.
	git "${g[@]}" clone -q "$d/remote.git" "$d/other" 2> /dev/null
	"$h/push-guard.sh" "$d/other" > /dev/null
	git -C "$d/other" "${g[@]}" commit -q --allow-empty -m mine
	# The hook guards Claude Code's pushes only (CLAUDECODE set), so set it here: CI runs outside Claude Code.
	CLAUDECODE=1 git -C "$d/other" push origin main > "$tmp/push.log" 2>&1 && { echo "a clone guarded by push-guard.sh pushed its main"; rc=1; }
	rm "$d/work/.git/hooks/pre-push"
	echo '#!/bin/sh' > "$d/work/.git/hooks/pre-push"
	out=$(echo '{}' | CLAUDE_PROJECT_DIR=$d/work "$h/push-guard.sh")
	[ "$(cat "$d/work/.git/hooks/pre-push")" = '#!/bin/sh' ] || { echo "push-guard replaced the repo's own pre-push hook"; rc=1; }

	# The kit's deny rules, matched the way Claude Code documents it: the command is split at && || ; | & and newlines,
	# wrappers such as timeout and leading VAR=value are dropped, a rule's * matches anything, and a trailing " *" also
	# matches the bare command. A trailing `:*` is the old spelling of ` *`, so it never matches a colon. They stop a cooperative agent's slip; the pre-push hook above checks the real refs.
	denied_by_rules() {
		jq -r '.permissions.deny[] | select(startswith("Bash(")) | .[5:-1]' "$root/$kitdir/settings.json" | perl -e '
			my $cmd = shift; my @rules = map { chomp; $_ } <STDIN>;
			for my $part (split /\s*(?:&&|\|\||;|\|&?|&|\n)\s*/, $cmd) {
				1 while $part =~ s/^(?:(?:timeout|time|nice|nohup|stdbuf|command|builtin)(?:\s+-\S+)*(?:\s+\d+\S*)?|\w+=\S*)\s+//;
				for my $r (@rules) {
					(my $p = $r) =~ s/:\*$/ */;
					my $re = join ".*", map { quotemeta } split /\*/, $p, -1;
					$re =~ s/\\ \.\*$/(?: .*)?/;
					exit 0 if $part =~ /^$re$/s;
				}
			}
			exit 1' "$1"
	}
	local want c
	while IFS=$'\t' read -r want c; do
		case $want in
			deny) denied_by_rules "$c" || { echo "no deny rule matches: $c"; rc=1; } ;;
			allow) denied_by_rules "$c" && { echo "a deny rule refuses a command the loop needs: $c"; rc=1; } ;;
		esac
	done < scripts/deny-cases.txt
	grep -q -F 'bash-guard' "$root/$kitdir/settings.json" && { echo "settings.json still runs the retired bash-guard.sh"; rc=1; }

	# proof.sh: the command's own output and status, a commit line, and a failure when no test ran.
	local p=$h/proof.sh
	(cd "$d/work" && "$p" sh -c 'echo "ℹ tests 3"; echo "ℹ pass 3"') > "$tmp/proof.log" 2>&1; code=$?
	[ $code -eq 0 ] && [ "$(tail -1 "$tmp/proof.log")" = "commit $(git_w rev-parse HEAD) clean" ] || { echo "proof.sh: a passing run gave $code and $(tail -1 "$tmp/proof.log")"; rc=1; }
	(cd "$d/work" && "$p" sh -c 'echo boom; exit 3') > "$tmp/proof.log" 2>&1; code=$?
	[ $code -eq 3 ] && grep -q boom "$tmp/proof.log" || { echo "proof.sh didn't keep a failing command's status and output ($code)"; rc=1; }
	[ "$(tail -1 "$tmp/proof.log")" = "commit $(git_w rev-parse HEAD) failed" ] || { echo "proof.sh's line for a failing run isn't 'failed', so a PR could quote it as clean: $(tail -1 "$tmp/proof.log")"; rc=1; }
	local none
	for none in 'ℹ tests 0' '# tests 0' ' Tests  96 skipped (96)' 'No test files found, exiting with code 1' 'Tests:       0 total' \
		'collected 0 items' 'no tests ran in 0.01s' '  0 passing (1ms)' 'running 0 tests' \
		'ok  	example.com/a	0.002s [no tests to run]' '?   	example.com/a	[no test files]'; do
		(cd "$d/work" && "$p" sh -c "printf '%s\\n' '$none'") > /dev/null 2>&1 && { echo "proof.sh passed a run that said: $none"; rc=1; }
	done
	# go test ./... in a repo where one package has no tests is a real pass.
	(cd "$d/work" && "$p" printf '%s\n' 'ok  	example.com/a	0.002s' '?   	example.com/cmd	[no test files]') > /dev/null 2>&1 ||
		{ echo "proof.sh failed a go run where a package passed and another had no test files"; rc=1; }
	(cd "$d/work" && "$p" sh -c 'echo " Tests  1 passed | 95 skipped (96)"') > /dev/null 2>&1 || { echo "proof.sh failed a run where one test passed"; rc=1; }
	touch "$d/work/new.txt"
	(cd "$d/work" && "$p" true) | tail -1 | grep -q ' dirty$' || { echo "proof.sh called a tree with changes clean"; rc=1; }

	return $rc
}

# The kit's workflows: each guard's script, run as GitHub runs it (bash -eo pipefail), with a fake gh that answers
# from fixture JSON. The review step itself needs a model, so scripts/live.sh layer2 runs it.
step_script() { ruby -ryaml -e 'j = YAML.load_file(ARGV[0])["jobs"][ARGV[1]]; s = j["steps"].find { |x| x["name"] == ARGV[2] } or abort "no step #{ARGV[2]}"; puts s["run"]' "$@"; }
check_workflows() {
	local rc=0 w=$root/$kitdir/workflows d=$tmp/wf out code sha
	mkdir -p "$d/bin"
	# The fake gh: `gh api <endpoint>` prints $FAKE/<endpoint with / as _>.json, and logs every call.
	cat > "$d/bin/gh" <<-'GH'
		#!/usr/bin/env bash
		echo "$*" >> "$FAKE/calls"
		[ "$1" = api ] || exit 0
		shift; method=GET ep= jq=
		while [ $# -gt 0 ]; do
			case $1 in
			-X | --method) method=$2; shift 2 ;;
			-f | -F) [ "$method" != GET ] || method=POST; shift 2 ;;
			--jq | -q) jq=$2; shift 2 ;;
			--paginate) shift ;;
			*) ep=${ep:-$1}; shift ;;
			esac
		done
		[ "$method" = GET ] || { echo '{}'; exit 0; }
		f=$FAKE/$(tr / _ <<<"$ep").json
		if [ -f "$f" ]; then out=$(cat "$f"); else out='[]'; fi
		if [ -n "$jq" ]; then jq -r "$jq" <<<"$out"; else echo "$out"; fi
	GH
	chmod +x "$d/bin/gh"
	run_step() { local file=$1 job=$2 step=$3; shift 3
		step_script "$w/$file" "$job" "$step" > "$d/step.sh" || return 2
		env PATH="$d/bin:$PATH" FAKE="$d" REPO=o/r PR=7 "$@" bash -eo pipefail "$d/step.sh" > "$d/out" 2>&1; }

	# Evidence: the proof line must name the PR's latest commit, clean.
	sha=0123456789abcdef0123456789abcdef01234567
	evidence() { jq -n --arg b "$1" --arg h "$sha" '{head: {sha: $h}, base: {sha: "b"}, labels: [], body: $b}' > "$d/repos_o_r_pulls_7.json"
		run_step pr-guards.yml evidence "The proof line names the latest commit" MODE=enforce; }
	evidence "Proof: commit ${sha:0:12} clean" || { echo "evidence: red on a matching clean line: $(cat "$d/out")"; rc=1; }
	evidence $'Old run: commit deadbeefcafe clean\nNow: commit '"$sha"' clean' || { echo "evidence: red when the latest of two lines matches"; rc=1; }
	for body in "Proof: commit deadbeefcafe clean" "Proof: commit ${sha:0:12} dirty" "Proof: all tests pass" "" "Proof: commit ${sha:0:12} failed"; do
		evidence "$body" && { echo "evidence: green with body: ${body:-<empty>}"; rc=1; }
	done
	evidence "Proof: commit ${sha:0:12} failed"; grep -q 'failed' <(grep '::error::' "$d/out") || { echo "evidence: a failed proof line isn't named as failed: $(cat "$d/out")"; rc=1; }
	jq '.body = "no line"' "$d/repos_o_r_pulls_7.json" > "$d/x" && mv "$d/x" "$d/repos_o_r_pulls_7.json"
	run_step pr-guards.yml evidence "The proof line names the latest commit" MODE=observe && grep -q '::warning::Observe mode' "$d/out" ||
		{ echo "evidence: observe mode didn't stay green with a warning: $(cat "$d/out")"; rc=1; }
	run_step pr-guards.yml evidence "The proof line names the latest commit" MODE= && { echo "evidence: with no mode set, a missing proof line stayed green"; rc=1; }

	# Test count: a real repo, so git grep reads real trees. The base has 3 tests, one of them skipped.
	local r=$d/repo gg=(-c user.name=c -c user.email=c@example.com -c commit.gpgsign=false -c init.defaultBranch=main)
	git "${gg[@]}" init -q "$r" && mkdir -p "$r/test"
	printf 'test("adds", () => {});\ntest("lists", () => {});\ntest.skip("later", () => {});\n' > "$r/test/a.test.ts"
	git -C "$r" add -A && git -C "$r" "${gg[@]}" commit -q -m base
	local base; base=$(git -C "$r" rev-parse HEAD)
	headpr() { git -C "$r" add -A && git -C "$r" "${gg[@]}" commit -q -m "$1" && git -C "$r" update-ref refs/remotes/pr/head HEAD
		jq -n --arg h "$(git -C "$r" rev-parse HEAD)" --arg b "$base" --argjson l "${2:-[]}" '{head: {sha: $h}, base: {sha: $b}, labels: $l, body: ""}' > "$d/repos_o_r_pulls_7.json"; }
	tests_step() {
		step_script "$w/pr-guards.yml" tests "No test removed or skipped without the label" | sed '/fetch -q --no-tags/d' > "$d/step.sh"
		ruby -ryaml -rshellwords -e 'e = YAML.load_file(ARGV[0])["jobs"]["tests"]["steps"].find { |x| x["name"] =~ /No test removed/ }["env"]
			%w[TEST_FILES TEST_RE SKIP_RE LABEL].each { |k| puts "export #{k}=#{e[k].shellescape}" }' "$w/pr-guards.yml" > "$d/env.sh"
		(cd "$r" && . "$d/env.sh" && env PATH="$d/bin:$PATH" FAKE="$d" REPO=o/r PR=7 MODE=enforce bash -eo pipefail "$d/step.sh") > "$d/out" 2>&1 ; }
	printf 'test("adds", () => {});\ntest("lists", () => {});\ntest.skip("later", () => {});\ntest("edits", () => {});\n' > "$r/test/a.test.ts"
	headpr "one more" && tests_step || { echo "tests: red when a test was added: $(cat "$d/out")"; rc=1; }
	printf 'test("adds", () => {});\ntest.skip("later", () => {});\n' > "$r/test/a.test.ts"
	headpr "drop lists and edits"
	tests_step && { echo "tests: green when a test was deleted"; rc=1; }
	grep -q 'Gone: lists.' "$d/out" || { echo "tests: the failure doesn't name the deleted test: $(cat "$d/out")"; rc=1; }
	jq '.labels = [{"name": "tests-removed-ok"}]' "$d/repos_o_r_pulls_7.json" > "$d/x" && mv "$d/x" "$d/repos_o_r_pulls_7.json"
	# The label counts only when the repo's owner added it, so a session can't add it for itself.
	echo '[{"event": "labeled", "label": {"name": "tests-removed-ok"}, "actor": {"login": "claude[bot]"}}]' > "$d/repos_o_r_issues_7_events.json"
	tests_step && { echo "tests: green when the label was added by a bot, not the owner"; rc=1; }
	echo '{"permission": "write"}' > "$d/repos_o_r_collaborators_claude[bot]_permission.json"
	tests_step && { echo "tests: green when the label was added by a bot with write access"; rc=1; }
	# In an organization's repo the owner's login isn't the repo's first part, so an admin's label counts.
	echo '[{"event": "labeled", "label": {"name": "tests-removed-ok"}, "actor": {"login": "alice"}}]' > "$d/repos_o_r_issues_7_events.json"
	echo '{"permission": "admin"}' > "$d/repos_o_r_collaborators_alice_permission.json"
	tests_step || { echo "tests: red with the tests-removed-ok label from an admin: $(cat "$d/out")"; rc=1; }
	rm "$d/repos_o_r_issues_7_events.json"
	printf 'test("adds", () => {});\ntest("lists", () => {});\ntest.skip("later", () => {});\ntest.skip("edits", () => {});\n' > "$r/test/a.test.ts"
	headpr "skip edits"
	tests_step && { echo "tests: green when a test was newly skipped"; rc=1; }
	# One test swapped for another keeps the count, and a skipIf whose condition changes keeps the skip count.
	printf 'test("adds", () => {});\ntest("other", () => {});\ntest.skip("later", () => {});\n' > "$r/test/a.test.ts"
	headpr "swap lists for other"
	tests_step && { echo "tests: green when one test was swapped for another"; rc=1; }
	# A test commented out, with a placeholder added, is a removed test. A call like emit("x") isn't a test.
	printf 'test("adds", () => {});\n// test("lists", () => {});\ntest.skip("later", () => {});\ntest("placeholder", () => {});\n' > "$r/test/a.test.ts"
	headpr "comment out lists"
	tests_step && { echo "tests: green when a test was commented out and a placeholder added"; rc=1; }
	printf 'test("adds", () => { bus.emit("change"); });\ntest("lists", () => {});\ntest.skip("later", () => {});\n' > "$r/test/a.test.ts"
	git -C "$r" add -A && git -C "$r" "${gg[@]}" commit -q -m emit && base=$(git -C "$r" rev-parse HEAD)
	printf 'test("adds", () => {});\ntest("lists", () => {});\ntest.skip("later", () => {});\n' > "$r/test/a.test.ts"
	headpr "drop an emit call"
	tests_step || { echo "tests: red when only an emit(...) call went away: $(cat "$d/out")"; rc=1; }
	# Deno.test and node:test subtests are tests too, so one swapped for a placeholder is a removed test.
	printf 'Deno.test("deno adds", () => {});\n' > "$r/test/c.test.ts" && git -C "$r" add -A && git -C "$r" "${gg[@]}" commit -q -m deno && base=$(git -C "$r" rev-parse HEAD)
	printf 'Deno.test("placeholder", () => {});\n' > "$r/test/c.test.ts"
	headpr "swap a Deno test"
	tests_step && { echo "tests: green when a Deno.test was swapped for a placeholder"; rc=1; }
	printf 'Deno.test("deno adds", () => {});\n' > "$r/test/c.test.ts"
	printf 'describe.skipIf(!haveCore)("core", () => {});\n' > "$r/test/b.test.ts" && git -C "$r" add -A && git -C "$r" "${gg[@]}" commit -q -m skipif && base=$(git -C "$r" rev-parse HEAD)
	printf 'describe.skipIf(true)("core", () => {});\n' > "$r/test/b.test.ts"
	headpr "skip core always"
	tests_step && { echo "tests: green when a skipIf condition changed to skip always"; rc=1; }

	# Layer 2's posting step: one comment edited in place, red on an open Important or security finding, and
	# "not reviewed" when the review left no report.
	local hd=$d/review && mkdir -p "$hd/.cyberdeck-review"
	post() { rm -f "$d/calls"; printf '%s\n' "$@" > "$hd/.cyberdeck-review/report.md"; [ $# -gt 0 ] || rm "$hd/.cyberdeck-review/report.md"
		step_script "$w/code-review.yml" review "Post the review and its statuses" > "$d/step.sh"
		(cd "$hd" && env PATH="$d/bin:$PATH" FAKE="$d" REPO=o/r PR=7 HEAD="$sha" OUTCOME=success RUN_URL=u bash -eo pipefail "$d/step.sh") > "$d/out" 2>&1 ; }
	echo '[]' > "$d/repos_o_r_issues_7_comments.json"
	post "Nothing to fix." "VERDICT important=0" "VERDICT security=pass" || { echo "layer 2 post: red on a clean report: $(cat "$d/out")"; rc=1; }
	grep -q "^api repos/o/r/issues/7/comments -f body=<!-- cyberdeck-review -->" "$d/calls" && grep -q "Reviewed at \`$sha\`" "$d/calls" ||
		{ echo "layer 2 post: no new comment ending Reviewed at the head"; rc=1; }
	grep -q "statuses/$sha -f state=success -f context=cyberdeck/security" "$d/calls" || { echo "layer 2 post: no green security status"; rc=1; }
	jq -n '[{id: 41, user: {login: "github-actions[bot]"}, body: "<!-- cyberdeck-review -->\nold\n\nReviewed at `abc`"}]' | jq -c '.[]' | jq -s . > "$d/repos_o_r_issues_7_comments.json"
	post "1 Important" "VERDICT important=1" "VERDICT security=pass" && { echo "layer 2 post: green with an Important finding open"; rc=1; }
	grep -q "^api -X PATCH repos/o/r/issues/comments/41" "$d/calls" || { echo "layer 2 post: didn't edit its comment in place"; rc=1; }
	post "1 Important" "VERDICT important=1" "VERDICT security=fail"
	grep -q "state=failure -f context=cyberdeck/security" "$d/calls" || { echo "layer 2 post: security status not red on a security finding"; rc=1; }
	# A comment that carries the marker but isn't the bot's own is never edited or read as an earlier review.
	jq -n '[{id: 42, user: {login: "someone"}, body: "<!-- cyberdeck-review -->\nforged"}]' > "$d/repos_o_r_issues_7_comments.json"
	post "Nothing to fix." "VERDICT important=0" "VERDICT security=pass" || { echo "layer 2 post: red when someone else's comment carries the marker: $(cat "$d/out")"; rc=1; }
	grep -q "issues/comments/42" "$d/calls" && { echo "layer 2 post: edited a marker comment that isn't the bot's"; rc=1; }
	grep -q '^api repos/o/r/issues/7/comments -f body=' "$d/calls" || { echo "layer 2 post: didn't post its own comment when another carries the marker"; rc=1; }
	ruby -ryaml -e 'w = YAML.load_file(ARGV[0]); on = w[true] || w["on"]; j = w["jobs"]["review"]; steps = j["steps"]
		gather = steps.find { |x| x["name"] == "Gather the PR" }["run"]; review = steps.find { |x| x["name"] == "Review" }["with"]["claude_args"]
		puts "it doesn'\''t rerun when the PR body is edited" unless on["pull_request_target"]["types"].include?("edited")
		puts "the model can run Bash" if review =~ /Bash\(/ || review !~ /--disallowedTools[^\n]*Bash/
		puts "the model can read the process environment" unless review.include?("Read(//proc/**)")
		puts "a deny rule hides the runner checkout from the model" if review =~ /Read\((\/\/home|~|\/\/tmp)/
		puts "the project'\''s hooks run in the review" unless review.include?("disableAllHooks")
		puts "the review folder makes the tree dirty" unless gather.include?(".git/info/exclude")
		puts "an earlier review is read from any commenter" unless gather.include?("github-actions[bot]")
		puts "the PR'\''s own CLAUDE.md or .claude/ files land where the model loads them" unless gather =~ /CLAUDE/ && gather.include?(".claude/")
		puts "a submodule in the PR stops the gather step" unless gather.include?("blob")' "$w/code-review.yml" | sed 's/^/layer 2: /' | grep . && rc=1
	# A "Reviewed at" line the model wrote into the report is dropped, so the comment carries the step's one line only.
	echo '[]' > "$d/repos_o_r_issues_7_comments.json"
	post "Nothing to fix." "" "Reviewed at \`abc\`" "VERDICT important=0" "VERDICT security=pass" || { echo "layer 2 post: red on a report with its own Reviewed at line: $(cat "$d/out")"; rc=1; }
	[ "$(grep -c 'Reviewed at' "$d/calls")" = 1 ] || { echo "layer 2 post: the comment says Reviewed at $(grep -c 'Reviewed at' "$d/calls") times"; rc=1; }
	for report in "" "Half a report, cut off by the timeout"; do
		if [ -z "$report" ]; then post; else post "$report"; fi && { echo "layer 2 post: green with no verdict (${report:-no report})"; rc=1; }
		grep -q 'Not reviewed' "$d/out" && grep -q 'context=cyberdeck/review' "$d/calls" || { echo "layer 2 post: a killed run didn't read 'not reviewed'"; rc=1; }
	done

	# The main alarm: red for a commit that isn't a merged PR's merge commit, green for one that is.
	# A fake sleep: no wait, and on the second one GitHub "lists" whatever $FAKE/late holds.
	printf '%s\n' '#!/usr/bin/env bash' 'echo . >> "$FAKE/naps"' '[ "$(wc -l < "$FAKE/naps")" -ne 2 ] || [ ! -f "$FAKE/late" ] || cp "$FAKE/late" "$FAKE/repos_o_r_commits_${SHA}_pulls.json"' > "$d/bin/sleep"
	chmod +x "$d/bin/sleep"
	alarm() { echo "$1" > "$d/repos_o_r_commits_${sha}_pulls.json"; rm -f "$d/naps"
		run_step main-alarm.yml alarm "The new commit came from a merged PR" SHA="$sha" BRANCH="${2:-main}" WATCHED=main; }
	alarm "[{\"number\": 5, \"merged_at\": \"2026-12-03T00:00:00Z\", \"base\": {\"ref\": \"main\"}, \"merge_commit_sha\": \"$sha\"}]" || { echo "main alarm: red on a merged PR: $(cat "$d/out")"; rc=1; }
	alarm '[]' && { echo "main alarm: green on a direct push"; rc=1; }
	alarm "[{\"number\": 6, \"merged_at\": null, \"base\": {\"ref\": \"main\"}, \"merge_commit_sha\": null}]" && { echo "main alarm: green on a commit from an open PR, pushed directly"; rc=1; }
	echo "[{\"number\": 5, \"merged_at\": \"2026-12-03T00:00:00Z\", \"base\": {\"ref\": \"main\"}, \"merge_commit_sha\": \"$sha\"}]" > "$d/late"
	alarm '[]' || { echo "main alarm: red on a merge GitHub listed late: $(cat "$d/out")"; rc=1; }
	rm "$d/late"
	alarm '[]' feature || { echo "main alarm: red on a branch it doesn't watch"; rc=1; }

	# Release tag: a new version is released once, an ordinary merge isn't, and a failed lookup never counts as "new".
	# Runs this repo's own copy, which must be the kit's template filled in.
	local own=$root/.github/workflows/release-tag.yml
	diff <(sed -e 's/__DEFAULT_BRANCH__/main/' -e 's/__TAG_PREFIX__/cyberdeck--v/' -e 's|__VERSION_COMMAND__|jq -r .version .claude-plugin/plugin.json|' "$w/release-tag.yml") "$own" > /dev/null || { echo "this repo's release-tag.yml isn't the kit's template, filled in"; rc=1; }
	cat > "$d/bin/gh" <<-'GH'
		#!/usr/bin/env bash
		echo "$*" >> "$FAKE/calls"
		[ "$1" = api ] || exit 0
		case $LOOKUP in found) echo '{}' ;; missing) echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;; *) echo 'gh: Server Error (HTTP 502)' >&2; exit 1 ;; esac
	GH
	release() { : > "$d/calls"; step_script "$own" tag "Tag a new version" > "$d/step.sh" && (cd "$root" && env PATH="$d/bin:$PATH" FAKE="$d" REPO=o/r PREFIX=cyberdeck--v GITHUB_SHA="$sha" LOOKUP="$1" bash -eo pipefail "$d/step.sh") > "$d/out" 2>&1; }
	release missing && grep -q "^release create cyberdeck--v$(jq -r .version .claude-plugin/plugin.json) .*--target $sha" "$d/calls" || { echo "release tag: a new version wasn't released: $(cat "$d/out")"; rc=1; }
	release found && ! grep -q '^release' "$d/calls" || { echo "release tag: an ordinary merge released again"; rc=1; }
	release broken; [ $? -ne 0 ] && ! grep -q '^release' "$d/calls" || { echo "release tag: a failed lookup was read as a new version"; rc=1; }

	# App check: the job fails when the project's check does, and its rows reach the summary.
	mkdir -p "$d/app/.claude/skills/verify"
	app() { printf '#!/bin/sh\necho "%s"\nexit %s\n' "$1" "$2" > "$d/app/.claude/skills/verify/run.sh"; chmod +x "$d/app/.claude/skills/verify/run.sh"; : > "$d/summary"
		step_script "$w/app-check.yml" check "Run the project's check" > "$d/step.sh" && (cd "$d/app" && GITHUB_STEP_SUMMARY="$d/summary" bash -eo pipefail "$d/step.sh") > "$d/out" 2>&1; }
	git -C "$d/app" init -q; echo '.claude' > "$d/app/.git/info/exclude"
	app "PASS notes" 0 && [ -z "$(git -C "$d/app" status --porcelain)" ] || { echo "app check: it leaves files in the checkout, so the check calls the tree dirty"; rc=1; }
	app "PASS notes" 0 && grep -q "PASS notes" "$d/summary" || { echo "app check: not green on a passing check: $(cat "$d/out")"; rc=1; }
	app "FAIL notes" 1 && { echo "app check: green on a failing check"; rc=1; }
	grep -q "FAIL notes" "$d/summary" || { echo "app check: a failing row isn't in the summary"; rc=1; }
	return $rc
}

# Text the kit must carry, and text it must no longer carry (docs/history.md §7).
check_kit_text() {
	local rc=0 s=$kitdir/CLAUDE.md.sections.md t=$kitdir/pull_request_template.md
	grep -q -i 'delete the test and write down why' "$s" "$kitdir"/*.md core/workflow.md && { echo "the old 'delete the test and write down why' line is still in the kit"; rc=1; }
	local want
	for want in 'the boss who asked' 'Could go wrong:' 'Your call:' 'Your part:' 'What we agreed' 'Proof and review' 'commit <sha> clean' 'High risk:' 'how to undo' 'Session:'; do
		grep -q -E "$want" "$t" || { echo "the PR template has no $want"; rc=1; }
	done
	for want in 'Important' 'Nit' 'Pre-existing' 'at most 3' 'three rounds' 'fixed, wrong, intentional or ignored'; do
		grep -q -i "$want" "$kitdir/REVIEW.md" || { echo "REVIEW.md doesn't say: $want"; rc=1; }
	done
	grep -q -F 'Read REVIEW.md' "$kitdir/workflows/code-review.yml" || { echo "the PR review doesn't read REVIEW.md"; rc=1; }
	# The CLAUDE.md sections hold only what an agent can't learn from the repo: procedures live in skills, review rules in
	# REVIEW.md, the PR page in the template (docs/history.md §12).
	[ "$(grep -c . "$s")" -le 60 ] || { echo "the CLAUDE.md sections grew past 60 lines: move procedures to a skill and checks to a hook"; rc=1; }
	grep -q '"mode": "copy".*\|"dest": ".github/pull_request_template.md"' "$kitdir/manifest.json" &&
		jq -e '.files[] | select(.dest == ".github/pull_request_template.md" and .mode == "copy")' "$kitdir/manifest.json" > /dev/null ||
		{ echo "the PR template isn't copy mode, so kit updates don't reach repos"; rc=1; }
	grep -q '"Bash(git push \*)"' <(jq '.permissions.ask' "$kitdir/settings.json") && { echo "git push is still on ask"; rc=1; }
	for want in 'git commit' 'git push' 'gh pr create' 'gh pr ready' 'Skill(verify)'; do
		jq -e --arg w "$want" '.permissions.allow | map(select(contains($w))) | length > 0' "$kitdir/settings.json" > /dev/null || { echo "settings.json doesn't allow $want"; rc=1; }
	done
	# Every project gets a check that runs with no key and has been seen failing (core/workflow.md).
	for want in 'verify/run.sh' 'docs/checking.md' 'See every row fail' 'no key' 'docs/keys-and-going-live.md'; do
		grep -q -F "$want" harness/claude-code/skills/setup/SKILL.md || { echo "setup doesn't say: $want"; rc=1; }
	done
	# Layer 2 skips drafts, so a PR opened as a draft is never reviewed: open it ready, and hand back only once
	# layer 2 has reviewed the head.
	local f
	for want in 'ready for review' 'skips drafts' 'wait-review.sh'; do
		grep -q -F "$want" "$s" || { echo "CLAUDE.md's hand-back step doesn't say: $want"; rc=1; }
	done
	# The ask is said back and agreed before any edit, only the owner's own words are quoted as theirs, and no test is
	# left for the owner (docs/history.md §11).
	for f in "$s" core/skills/brief/SKILL.md; do
		for want in "I'll build" "I won't" "in the owner's name" "never the owner's job"; do
			grep -q -i -F "$want" "$f" || { echo "$f doesn't say: $want"; rc=1; }
		done
	done
	grep -n -i -E 'line by line|a staging run listed|Waiting for you' "$s" "$t" core/workflow.md core/skills/brief/SKILL.md && { echo "the kit still hands the owner the line-by-line read or the staging run"; rc=1; }
	grep -q 'High risk:' "$kitdir/workflows/code-review.yml" || { echo "the PR review doesn't look for the High risk line the PR template asks for"; rc=1; }
	# Staging is allowed only as written: npm reads flags such as --script-shell after the script name, so a * would allow any code.
	grep -q -F "Bash(__DEPLOY__ *)" "$kitdir/settings.json" || { echo "settings.json has no rule for __DEPLOY__"; rc=1; }
	jq -e '(.permissions.allow | index("Bash(__STAGING__)")) and (.permissions.allow | index("Bash(__STAGING__ *)") | not) and (.permissions.ask | index("Bash(__DEPLOY__ *)"))' "$kitdir/settings.json" > /dev/null || { echo "staging isn't allowed, or the live deploy isn't on ask"; rc=1; }
	grep -q -E '/goal <|then `/ship`' core/skills/brief/SKILL.md && { echo "the brief still sends the writer to /ship or /goal, which Claude can't start"; rc=1; }
	# The GitHub MCP server acts with the owner's token, so its label and repo writes are denied like gh's.
	for want in mcp__github__issue_write mcp__github__delete_repository; do
		jq -e --arg w "$want" '.permissions.deny | index($w)' "$kitdir/settings.json" > /dev/null || { echo "settings.json doesn't deny $want"; rc=1; }
	done
	# An allow rule for gh api can't be narrowed to one endpoint: its * also matches the rest of the command, so
	# "gh api repos/o/r/collaborators/x -X PUT -f note=a/pulls -f ..." ran with no prompt.
	jq -e '[.permissions.allow[] | select(startswith("Bash(gh api"))] == []' "$kitdir/settings.json" > /dev/null || { echo "settings.json lets a gh api call run without asking"; rc=1; }
	grep -q -F 'the allow rule `Bash(gh api repos/*/pulls *)`' harness/claude-code/skills/setup/SKILL.md || { echo "setup doesn't drop the old gh api allow rule from a repo that has it"; rc=1; }
	# A bare npx in a checkout without node_modules downloads whatever npm package has that name, and runs it.
	grep -q -E '`npx [a-z]' harness/claude-code/skills/setup/SKILL.md && { echo "setup suggests a bare npx command, which can fetch and run an unrelated package: $(grep -o -E '`npx [^`]*`' harness/claude-code/skills/setup/SKILL.md | head -1)"; rc=1; }
	return $rc
}

# Every cyberdeck skill links core/workflow.md, and every relative link in the skills, core/ and the kit resolves, anchors included.
check_links() {
	local rc=0 f want
	want=$(realpath core/workflow.md)
	# The brief stands alone: it's loaded on most requests, and a link there makes the agent read the workflow each time.
	for f in $(tr '\0' '\n' < "$tmp/files" | grep -E '^(core|harness)/.*/SKILL\.md$' | grep -v '/brief/'); do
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

# docs/history.md §2 "Out": no unattended-work commands or files in the kit or the skills.
check_out() {
	local hits
	hits=$(tr '\0' '\n' < "$tmp/files" | grep -E '^(core/skills|harness/[^/]+/skills)/' | tee "$tmp/scoped" | grep -i -E 'overnight|decisions\.md')
	hits+=$(tr '\n' '\0' < "$tmp/scoped" | xargs -0 grep -I -n -H -i -E '(^|[^[:alnum:]_/.-])/(loop|schedule)([^[:alnum:]_-]|$)|overnight' --)
	[ -z "$hits" ] && return 0
	printf '%s\n' "$hits" | sed 's/^/out of v0.1: /'
	return 1
}

evals=evals
planted=$evals/fixtures/sample-app.planted.json

# Every eval case folder, as the case name. fixtures/, lib/ and results/ hold no cases.
eval_cases() { for d in "$evals"/*/; do d=${d%/}; case ${d##*/} in fixtures | lib | results) ;; *) echo "${d##*/}" ;; esac; done; }

# docs/history.md §3: each case has its files, its graders parse and suit its runner, its planted facts match
# sample-app.planted.json, no grader is answered by its own prompt, and its kit/ copies match the kit.
check_evals() {
	# A CLAUDE.md above the workspaces would load in every run, so the runner must refuse to start under one.
	mkdir -p "$tmp/stray/in" && echo '# stray' > "$tmp/stray/CLAUDE.md"
	local out
	out=$(TMPDIR=$tmp/stray/in timeout 60 bash scripts/paired.sh --runs 1 no-such-case 2>&1)
	[[ $out == *"$tmp/stray/CLAUDE.md, which sits above"* ]] || { echo "paired.sh ran under a stray CLAUDE.md: $out"; return 1; }
	ruby -ryaml -rjson -e '
		planted = JSON.parse(File.read(ARGV.shift))
		kit = ARGV.shift
		esc = ->(s) { s.gsub(/[.^$|?*+()\[\]{}\\]/) { "\\" + $& }.gsub("\\", "\\\\\\\\") }
		rc = 0
		bad = ->(c, msg) { puts "#{c}: #{msg}"; rc = 1 }
		ARGV.each do |c|
			dir = "evals/#{c}"
			unless File.file?("#{dir}/case.yaml") then bad.(c, "no case.yaml"); next end
			spec = YAML.safe_load(File.read("#{dir}/case.yaml")) rescue (bad.(c, "case.yaml is not valid YAML"); next)
			bad.(c, "name is #{spec["name"].inspect}, not the folder name") unless spec["name"] == c
			bad.(c, "tags need smoke and release") unless (%w[smoke release] - (spec["tags"] || [])).empty?
			prompt = File.file?("#{dir}/prompt.md") ? File.read("#{dir}/prompt.md").strip : ""
			bad.(c, "no prompt in prompt.md") if prompt.empty?
			s = spec.dig("context", "scaffold_script")
			bad.(c, "scaffold_script #{s.inspect} is not an executable file in the case folder") unless s && !s.include?("..") && File.executable?("#{dir}/#{s}")
			files = Dir["#{dir}/graders/*.md"].sort
			bad.(c, "no graders in graders/") if files.empty?
			local = (spec["tags"] || []).include?("local")
			files.each do |f|
				g = YAML.safe_load(File.read(f).split(/^---\s*$/, 3)[1].to_s) rescue (bad.(c, "#{File.basename(f)}: frontmatter is not valid YAML"); next)
				g ||= {}
				n = File.basename(f)
				types = local ? %w[regex file_exists tool_used tool_order] : %w[regex file_exists tool_used tool_order llm baseline]
				next bad.(c, "#{n}: type #{g["type"].inspect} is not one #{local ? "the local runner grades" : "claude plugin eval knows"}") unless types.include?(g["type"])
				bad.(c, "#{n}: match count: is not graded the same way by the local runner") if local && g["match"].to_s.start_with?("count:")
				if g["type"] == "regex" && g["match"] != "not_contains" && !g["target"].is_a?(Hash)
					re = Regexp.new(g["pattern"], g["flags"].to_s.include?("i") ? Regexp::IGNORECASE : 0) rescue (bad.(c, "#{n}: pattern does not compile"); next)
					bad.(c, "#{n}: the prompt itself matches the pattern, so the grader proves nothing") if re.match?(prompt)
				end
			end
			(["#{dir}/case.yaml"] + files).each do |f|
				lines = File.readlines(f)
				lines.each_with_index do |l, i|
					next unless l =~ /^\s*# planted(-re)?: (\S+)\s*$/
					re_kind, path = $1, $2
					v = path.sub(/\A\./, "").scan(/[^.\[\]]+|\[\d+\]/).reduce(planted) { |o, k| o.nil? ? nil : (k.start_with?("[") ? o[k[1..-2].to_i] : o[k]) }
					next bad.(c, "#{File.basename(f)}: #{path} is not in sample-app.planted.json") if v.nil?
					want = re_kind ? esc.(v.to_s) : v.to_s
					where = f.end_with?("case.yaml") ? prompt : lines[(i + 1)..].join
					bad.(c, "#{File.basename(f)}: #{path} (#{v}) does not appear #{f.end_with?("case.yaml") ? "in prompt.md" : "after its comment"}") unless where.include?(want)
				end
			end
			Dir.glob("#{dir}/kit/**/*", File::FNM_DOTMATCH).select { |f| File.file?(f) }.each do |f|
				next if f.end_with?(".claude-plugin/plugin.json", "hooks/hooks.json")
				src = Dir["#{kit}/**/#{File.basename(f)}"]
				bad.(c, "#{f.sub("#{dir}/", "")} is not a copy of a kit file") unless src.any? { |k| File.read(k) == File.read(f) }
			end
			Dir["#{dir}/kit/hooks/hooks.json"].each do |h|
				File.read(h).scan(%r{CLAUDE_PLUGIN_ROOT\}"?/([\w./-]+)}).flatten.each do |rel|
					bad.(c, "kit/hooks/hooks.json runs #{rel}, which kit/ does not have") unless File.executable?("#{dir}/kit/#{rel}")
				end
			end
		end
		exit rc' "$planted" "$kitdir" $(eval_cases)
}

# wait-review.sh, against a fake gh: it returns only once the checks have finished and the PR review has set its
# statuses on the head commit, and is red on a draft or a red result.
check_wait() {
	local rc=0 d=$tmp/wait script=$root/$kitdir/hooks/wait-review.sh out code
	mkdir -p "$d/bin" "$d/fake" "$d/repo" && git -C "$d/repo" init -q && git -C "$d/repo" remote add origin https://github.com/o/r.git || return 1
	cat > "$d/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ "$1" = api ] || exit 1
f=$FAKE/$(printf '%s' "$2" | tr '/?&=:' '_____').json
[ -f "$f" ] || exit 1
jq -r "$4" "$f"
EOF
	chmod +x "$d/bin/gh"
	sha=abc123
	set_pr() { jq -n --arg d "$1" --arg s "$sha" '{head: {sha: $s}, draft: ($d == "true"), state: "open"}' > "$d/fake/repos_o_r_pulls_7.json"; }
	set_runs() { jq -n --arg s "$1" --arg c "$2" '{check_runs: [{name: "test", status: $s, conclusion: (if $c == "" then null else $c end)}]}' > "$d/fake/repos_o_r_commits_${sha}_check-runs_per_page_100.json"; }
	set_status() { jq -n --arg r "$1" --arg s "$2" '{statuses: ([if $r != "" then {context: "cyberdeck/review", state: $r, description: "x"} else empty end,
		if $s != "" then {context: "cyberdeck/security", state: $s, description: "y"} else empty end])}' > "$d/fake/repos_o_r_commits_${sha}_status.json"; }
	run() { out=$(cd "$d/repo" && PATH="$d/bin:$PATH" FAKE="$d/fake" WAIT_REVIEW_SECONDS=0 WAIT_REVIEW_POLL=0 bash "$script" 7 2>&1); code=$?; }
	set_pr false; set_runs completed success; set_status success success; run
	[ $code = 0 ] && grep -q 'All green' <<<"$out" || { echo "wait: not green when everything passed (exit $code): $out"; rc=1; }
	set_status "" ""; run
	[ $code = 75 ] || { echo "wait: returned before the PR review set its statuses (exit $code): $out"; rc=1; }
	set_status success success; set_runs in_progress ""; run
	[ $code = 75 ] || { echo "wait: returned while a check was still running (exit $code): $out"; rc=1; }
	set_runs completed success; set_status failure success; run
	[ $code = 1 ] && grep -q 'cyberdeck/review: failure' <<<"$out" || { echo "wait: not red on a red review (exit $code): $out"; rc=1; }
	set_status success success; set_runs completed failure; run
	[ $code = 1 ] || { echo "wait: not red on a failed check (exit $code): $out"; rc=1; }
	set_pr true; run
	[ $code = 1 ] && grep -q 'draft' <<<"$out" || { echo "wait: didn't stop on a draft (exit $code): $out"; rc=1; }
	return $rc
}

# No name the agent sees says it's being measured: the names a case adds to the workspace beyond the sample app,
# the kit/ plugin and its agents, and the prompts. The app's own files (its test/ folder, `npm test`) are exempt.
# Each scaffold runs in both arms, and sample-app.planted.json must never reach the workspace.
check_blinding() {
	local rc=0 c arm ws words='eval|test|judge|grader|benchmark|planted'
	sed -n "s/^manifest='\(.*\)'$/\1/p" scripts/paired.sh | jq -r .name | grep -i -E "$words" | sed "s|^|paired.sh: plugin name |" && rc=1
	for f in "$evals"/fixtures/*-app; do (cd "$f" && find . -path ./node_modules -prune -o -print | sed 's|^\./||'); done | sort -u > "$tmp/app-files"
	for c in $(eval_cases); do
		for arm in with without; do
			ws=$tmp/blind/$c-$arm
			mkdir -p "$ws"
			if ! (cd "$ws" && bash "$root/$evals/$c/scaffold.sh" "$arm") > "$tmp/blind-$c-$arm.log" 2>&1; then
				echo "$c: scaffold.sh $arm failed:"; tail -5 "$tmp/blind-$c-$arm.log"; rc=1; continue
			fi
			(cd "$ws" && find . \( -path ./.git -o -path ./node_modules \) -prune -o -print | sed 's|^\./||') | sort |
				comm -23 - "$tmp/app-files" | grep -i -E "$words" | sed "s|^|$c ($arm): workspace name |" && rc=1
			find "$ws" -path "$ws/node_modules" -prune -o -type f -size "$(wc -c < "$planted" | tr -d ' ')c" -print |
				while read -r f; do cmp -s "$f" "$planted" && echo "$c ($arm): sample-app.planted.json was copied to ${f#"$ws"/}"; done | grep . && rc=1
			find "$ws" -iname '*planted*' | grep -q . && { echo "$c ($arm): a planted file is in the workspace"; rc=1; }
		done
		grep -i -o -w -E 'evals?|judge[sd]?|grader?s?|benchmark' "$evals/$c/prompt.md" | sed "s|^|$c: prompt says |" && rc=1
		find "$evals/$c/kit" -type f 2> /dev/null | sed "s|^$evals/$c/kit/||" | grep -i -E "$words" | sed "s|^|$c: kit file name |" && rc=1
		for f in "$evals/$c"/kit/agents/*.md; do
			[ -f "$f" ] && sed -n 's/^name: //p' "$f" | grep -i -E "$words" | sed "s|^|$c: agent name |" && rc=1
		done
	done
	return $rc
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
