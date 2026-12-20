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
	anywhere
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
# kit.sh and the plugin's hook list guarded repos here. Tests never touch the real list.
export CYBERDECK_HOME=$tmp/cyberdeck-home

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
	git -C "$r2" init -q 2> /dev/null; git -C "$r2" remote add origin https://github.com/Some-Owner/Kit-Repo.git
	bash "$kitsh" apply "$r2" > /dev/null && bash "$kitsh" apply "$r2" > /dev/null
	[ "$(grep -c -x 'some-owner/kit-repo' "$CYBERDECK_HOME/repos" 2> /dev/null)" = 1 ] || { echo "apply didn't list the repo for the plugin's guard exactly once"; return 1; }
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

# The push guard (pre-push.sh, push-guard.sh, bash-guard.sh) and the proof line (proof.sh), against throwaway repos and
# a throwaway bare remote. Never a real remote.
check_guard() {
	local rc=0 h=$root/$kitdir/hooks d=$tmp/guard out code
	local g=(-c user.name=c -c user.email=c@example.com -c commit.gpgsign=false -c init.defaultBranch=main)
	mkdir -p "$d" && git "${g[@]}" init -q --bare "$d/remote.git" && git "${g[@]}" clone -q "$d/remote.git" "$d/work" 2> /dev/null || { echo "couldn't make the test repos"; return 1; }
	mkdir -p "$d/work/.claude/hooks" && cp "$h"/pre-push.sh "$h"/push-guard.sh "$h"/bash-guard.sh "$d/work/.claude/hooks/" && echo .claude >> "$d/work/.git/info/exclude"
	git_w() { CLAUDECODE=1 git -C "$d/work" "${g[@]}" "$@"; }
	git_w commit -q --allow-empty -m one && git_w push -q origin main 2> /dev/null
	out=$(echo '{}' | CLAUDE_PROJECT_DIR=$d/work "$d/work/.claude/hooks/push-guard.sh")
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

	# The Bash hook, fed the JSON Claude Code sends it. Some refused commands are refused by design: a call that mentions
	# git or gh holds only git, gh, cd and readers, so npm, loops and xargs go in their own call.
	bash_hook() { jq -n --arg c "$1" --arg cwd "${2:-$d/work}" '{tool_input: {command: $c}, cwd: $cwd}' | CLAUDE_PROJECT_DIR=$d/work "$d/work/.claude/hooks/bash-guard.sh"; }
	local c
	git_w config alias.sneak 'push --no-verify'
	git_w config alias.ci commit && git_w config alias.pf 'push --force'
	for c in "git push --force origin task" "git push -f origin task" "git push --force-with-lease origin task" "git push --no-verify origin task" \
		"git -c core.hooksPath=/dev/null push origin task" "git push origin --delete task" "git push origin :task" "git push origin +task" \
		"git push --tags" "git push --mirror" "git commit --no-verify -m x" "gh pr merge 3 --squash" "gh api -X POST repos/o/r/actions/workflows/ci.yml/dispatches -f ref=main" "gh api -X POST repos/o/r/actions/runs/5/rerun/x" "cd /tmp && gh pr merge 3" \
		"gh api -X PATCH repos/o/r/git/refs/heads/main -f sha=abc" "gh api repos/o/r/git/refs -f ref=refs/heads/main -f sha=abc" \
		"gh api --method PUT repos/o/r/pulls/3/merge" "gh api graphql -f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'" \
		"echo hi; git push --force" "bash -c 'git push --force origin task'" "env git push --no-verify origin task" \
		"command git push -f origin task" "time git push --force origin task" "/usr/bin/env FOO=1 git push --no-verify" \
		"GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null git push origin task" \
		"GIT_DIR=/tmp/x/.git git push origin task" "git -c alias.p=push p origin task" "git sneak origin task" \
		"gh api -XDELETE repos/o/r/git/refs/heads/main" "gh api repos/o/r/git/refs/heads/main -XPATCH -fsha=abc -Fforce=true" \
		"gh api -fref=refs/heads/main -fsha=abc repos/o/r/git/refs" "gh api --method=DELETE repos/o/r/git/refs/heads/main" \
		"gh api -XPUT repos/o/r/pulls/3/merge" "gh api graphql -F query=@m.gql" "gh api graphql --input body.json" \
		'bash -c "cd /tmp && git push --no-verify origin task"' "bash -lc 'git push --force origin task'" \
		"(cd $d/other && git push origin main)" "pushd $d/other && git push origin task" \
		"if true; then git push --force origin task; fi" "! git push --no-verify origin task" \
		'echo "$(git push --no-verify origin task)"' 'echo `git push --force origin task`' \
		"nice -n 5 git push --no-verify origin task" "env -u FOO git push --no-verify origin task" \
		"timeout -s KILL 5 git push --force origin task" "eval 'git push --force origin task'" "echo task | xargs git push origin" \
		$'bash <<\'EOF\'\ngit push --force origin task\nEOF' "echo 'git push --force origin task' | bash" \
		$'git commit --no-verify -m "$(cat <<\'EOF\'\nIt\'s done\nEOF\n)"' "git push --force origin 'task" \
		"gh pr edit 3 --add-label tests-removed-ok" "gh pr edit 3 --add-label=bug,tests-removed-ok" "gh pr create --fill --label tests-removed-ok" \
		"env -u CLAUDECODE git push origin task" "CLAUDECODE= git push origin task" "unset CLAUDECODE; git push origin task" \
		"git push \$'--no-verify' origin task" "echo \$'\\'' ; git push --no-verify origin task ; echo ''" 'git push $"--force" origin task' \
		"env -i HOME=/x PATH=/usr/bin bash -c 'git push origin task'" "exec -c git push origin task" "env CLAUDE''CODE= git push origin task" \
		"export -n CLAUDECODE; git push origin task" \
		$'bash <<\'EOF\' | cat\ngit push --force origin task\nEOF' $'bash <<\'EOF\' && true\ngit push --force origin task\nEOF' \
		$'cat <<EOF\n$(git push --force origin task)\nEOF' "echo | xargs sh -c 'git push --no-verify origin task'" \
		"echo | xargs -n 1 bash -c 'git push --force origin task'" \
		"bash -O extglob -c 'git push --no-verify origin task'" "bash --rcfile /dev/null -c 'git push --force origin task'" \
		"gh pr create --fill -ltests-removed-ok" "gh pr edit 3 --add-label TESTS-REMOVED-OK" 'gh api graphql -f query="$(cat m.gql)"' \
		'gh api graphql -f query=$Q' "git push --no-verif origin task" "git push --forc origin task" "git push --del origin task" \
		"git commit --no-verif -m x" "git -c core.hooksPath=/dev/null commit -m x" "gh release create v9 --target main" \
		"gh variable set CYBERDECK_GUARDS --body observe" "gh pr -R o/r merge 3" "gh workflow disable pr-guards.yml" "gh repo delete o/r --yes" \
		"bash -euo pipefail -c 'git push --no-verify origin task'" $'bash -eo pipefail <<\'EOF\'\ngit push --force origin task\nEOF' \
		$'env -i PATH=/usr/bin bash <<\'EOF\'\ngit push origin task\nEOF' "printf -v CLAUDECODE ''; git push origin task" \
		$'IFS= read -r CLAUDECODE <<< \'\'; git push origin task' "for CLAUDECODE in ''; do git push origin task; done" \
		"declare -n r=CLAUDECODE" "env --uns CLAUDECODE git push origin task" "gh pr create --fill -l=tests-removed-ok" \
		"gh pr create --fill -dl tests-removed-ok" "gh pr create --fill --draft" "gh pr create -d --fill" "gh pr create --draft=true --fill" \
		"gh -R o/r pr create --fill --draft" "gh pr ready 3 --undo" "gh api repos/o/r/pulls -f title=x -f head=t -f base=main -F draft=true" \
		$'bash -s x <<\'EOF\'\ngit push --no-verify origin task\nEOF' \
		"echo 'git push --no-verify origin task' | bash -s x" $'source /dev/stdin <<\'EOF\'\ngit push --force origin task\nEOF' \
		"timeout --sig KILL 60 git push origin task" $'cat <<\'A\' > /tmp/x; bash <<\'B\'\nhi\nA\ngit push --no-verify origin task\nB' \
		"echo | xargs -J % sh -c 'git push --no-verify origin task' %" "X+=1 git push --force origin task" 'X=git; $X push origin task' \
		'git push origin "$BRANCH"' 'git commit -m "$MSG"' "find . -name x -exec git push origin task \\;" 'gh pr edit 3 --body "$B"' \
		$'git push "$(cat <<\'EOF\'\n--no-verify\nEOF\n)" origin task' $'unset "$(cat <<\'EOF\'\nCLAUDECODE\nEOF\n)"; git push origin task' \
		$'gh pr edit 3 --add-label "$(cat <<\'EOF\'\ntests-removed-ok\nEOF\n)"' "git push --no-verif{y,} origin task" \
		"git {push,--no-verify} origin task" "unset CLAUDE{CODE,}; git push origin task" "gh api {repos/o/r/pulls/3/merge,-XPUT}" \
		$'git push "--no-\\\nverify" origin task' "eval unset CLAUDECODE; git push origin task" "builtin unset CLAUDECODE; git push origin task" \
		"command unset CLAUDECODE; git push origin task" "time unset CLAUDECODE; git push origin task" "builtin cd $d/other && git push origin task" \
		"printf -vCLAUDECODE ''; git push origin task" 'V=CLAUDECODE; unset $V; git push origin task' 'unset ${!CLAUDE*}; git push origin task' \
		"CLAUDECODE[0]=1 git push origin task" "env -uCLAUDECODE npm run release" 'X=git; command $X push --no-verify origin task' \
		$'C=\'git push --no-verify origin task\'; eval "$C"' "source <(echo 'git push --no-verify origin task')" \
		"echo 'git push --no-verify origin task' | xargs -I{} sh -c '{}'" "\$'\\x67it' push --no-verify origin task" "\$'\\x67h' pr merge 3 --squash" \
		"gh release create v9 --target main --notes -h" "gh variable set CYBERDECK_GUARDS --body -h" "gh api -iXPUT repos/o/r/pulls/3/merge" \
		"gh api repos/o/r/issues/3/labels -if 'labels[]=tests-removed-ok'" "gh pr -b view merge 3 --squash" \
		"git --attr-source HEAD push --no-verify origin task" "git ci --no-verify -m x" "git pf origin task" \
		"export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null; git push origin task" \
		"set -a; GIT_DIR=/tmp/o/.git; git push origin task" "function f { git push origin task; }; f" "coproc git push origin task" \
		"trap 'git push --no-verify origin task' EXIT" "tcsh -c 'git push --no-verify origin task'" "xcrun git push origin task" \
		"python3 -c \"import os; os.system('git push --no-verify origin task')\"" '"$(git --exec-path)"/git-push --no-verify origin task' \
		"=git push --no-verify origin task" "noglob git push origin task" 'X=--no-verify; git push $~X origin task' \
		"bash -c \"\$(printf 'git push --no-verify origin task')\"" "printf 'git push' | bash" \
		$'git push "$(cat <<-\'EOF\'\n\t--no-verify\n\tEOF\n)" origin task' $'gh pr edit 3 --add-label "$(cat <<-\'EOF\'\n\ttests-removed-ok\n\tEOF\n)"' \
		"eval unset CLAUDECODE; npm run release" "builtin unset CLAUDECODE; make release" "nohup env -u CLAUDECODE npm run release" \
		"bash -c 'unset CLAUDECODE; npm run release'" "print -v CLAUDECODE ''; npm run release" 'V=CLAUDECODE; unset $V; npm run release' \
		"git -c core.fsmonitor='git push --no-verify origin task; :' status" 'M=-XPUT; gh api repos/o/r/pulls/3/merge $M' \
		'gh api repos/o/r/pulls/3/merge $(echo -XPUT)' 'HUSKY=0 git commit -m wip' 'SKIP=eslint git commit -m wip' "git merge --no-verify task" \
		$'python3 <<\'EOF\'\nimport os\nos.system(\'git push --no-verify origin task\')\nEOF' "git rebase -x 'git push --no-verify origin task' HEAD~1" \
		"git submodule foreach 'git push --force origin task'" 'cat =(git push --no-verify origin task)' "ls *(e:'git push --no-verify origin task':)" \
		'if [[ -n x ]] git push --no-verify origin task' ': ${CLAUDECODE::=}; git push origin task' "gh pr edit 3 --add-label '\"tests-removed-ok\"'" \
		'echo `echo \`git push --no-verify origin task\``' $'cat <<E\\;true\nx\nE;true\ngit push --no-verify origin task' \
		"bash -c 'X=gi; \${X}t push origin task'" "git config core.hooksPath /dev/null" \
		$'IFS=$\'\\n\' read -ra f <<< "$(git ls-files)"' "git ls-files | xargs grep -n 'git push'" "find . -name '*.sh' -exec grep -l 'gh api' {} +" \
		"git -c core.pager=cat log -1" 'for f in a b; do git push origin "$f"; done' "for d in $d/other; do cd \$d; git push origin task; done" \
		"git ls-files | sed -i s/a/b/ x" "git status; sed -n '1w x' f" "git status; sed -n 's/[/x/;/]/,/w f/p' f" "git log | sed 's/x/touch y/e'" "git status; sed -f s f" "git log | awk '{system(\$0)}'" \
		"git log | awk '{print > \"x\"}'" "git status; find . -delete" "git status; find . -exec rm {} +" "gh api x | base64 -d -o f" "git status; sed -n p f -i" \
		"git status; find .git/hooks -name pre-push \$(echo -delete)" "git status; base64 -d -i a \$(echo -o) .git/hooks/pre-push" "git status; sed -n p \$(echo -i) f" \
		'for f in $(git push --force origin task); do echo "$f"; done' "npm test && git push origin task" "set -euo pipefail; git status" \
		$'echo $(( $(git push --no-verify origin main) ))' $'((git push --no-verify origin main) )' \
		$'echo $((git push --no-verify origin main) )' $'(( ${CLAUDECODE::=}0 )); git push origin main' \
		$'gh api repos/o/r/pulls/3/merge$(echo \'\' -XPUT)' $'git merge task$(echo \'\' --no-verify)' \
		$'git am x.patch$(echo \'\' --no-verify)' \
		$'git difftool -y -x \'git push --no-verify origin main; true\' HEAD~1' \
		$'git grep -O\'git push --no-verify origin main;\' foo' \
		$'git fetch --upload-pack=\'git push --no-verify origin main; git-upload-pack\' .' \
		$'git ls-remote --upload-pack=\'x\' .' \
		$'git push --receive-pack=\'git push --no-verify origin main; git-receive-pack\' . HEAD:refs/heads/x' \
		$'git filter-branch -f --tree-filter \'git push --no-verify origin main\' HEAD~1..HEAD' \
		$'git rebase --exe \'git push --no-verify origin main\' HEAD~1' \
		$'git rebase --ex=\'git push --no-verify origin main\' HEAD~1' \
		$'env -i PATH="$PATH" HOME="$HOME" npm run release' $'env - npm run release' $'exec -c npm run release' \
		$'nohup /Library/Developer/CommandLineTools/usr/libexec/git-core/git-push --no-verify origin main' \
		$'git send-pack ssh://example.invalid/o/r.git HEAD:refs/heads/main' $'GIT push --no-verify origin main' \
		$'GH pr merge 3 --admin' $'gh api -X PATCH \'repos/o/r#/pulls/1\' -f default_branch=x' \
		$'cat <<$\'EOF\'\nx\nEOF\ngit push --no-verify origin main'; do
		bash_hook "$c" | grep -q '"permissionDecision": "deny"' || { echo "bash-guard allowed: $c"; rc=1; }
	done
	for c in "git push origin task" "git push origin HEAD" "git push -u origin task" "gh pr create --fill" "gh pr view 3" "gh pr ready 3" \
		"gh api repos/o/r/pulls -f title=x -f head=task -f base=main" "gh api -X PATCH repos/o/r/pulls/3 -f body=x" "gh api repos/o/r/pulls/3" \
		"gh api repos/o/r/issues/3/comments -f body=x" "gh pr create --fill --draft=false" ".claude/hooks/wait-review.sh 3" "gh api graphql -f query='{ viewer { login } }'" "git status" "npm test" \
		$'git commit -m "$(cat <<\'EOF\'\nFix the push guard\n\nIt\'s done; no --force.\nEOF\n)"' "git push origin HEAD 2>&1 | tail -3" \
		"(cd sub && npm test)" "echo push it" "gh pr edit 3 --add-label bug" 'gh pr create --title x --body "Only the owner adds tests-removed-ok"' \
		"git commit -m 'Say --no-verify in a message'" "gh api -XGET repos/o/r/pulls/3" "gh api -X POST repos/o/r/actions/runs/5/rerun" "gh api --method POST repos/o/r/actions/runs/5/rerun-failed-jobs" "gh api -X POST repos/o/r/actions/jobs/7/rerun" "gh api -fbody=x repos/o/r/issues/3/comments" \
		"grep -rn CLAUDECODE ." 'echo "$CLAUDECODE"' "printenv CLAUDE_CODE_REMOTE_SESSION_ID" 'test -n "$CLAUDE_CODE_REMOTE_SESSION_ID" && echo yes' "git commit -m 'pre-push reads CLAUDECODE'" "git push --dry-run origin task" \
		$'cat <<\'EOF\' > notes.md\n$(git push --force origin task)\nEOF' $'gh pr create --title x --body-file - <<\'EOF\'\nNo git push --force here.\nEOF' \
		"echo a | xargs grep -l foo" "bash -O extglob -c 'npm test'" "gh run view 5 --log-failed" "gh pr checks 3 --watch" \
		"gh issue view 3" "gh repo view" "gh auth status" "gh pr diff 3" "gh pr comment 3 --body x" "gh pr list --state open" \
		"gh search prs foo" "gh release view" "gh workflow list" "gh pr -R o/r view 3" "git commit -m x" \
		"gh api graphql --paginate -f query='query(\$endCursor: String) { viewer { repositories(first: 100, after: \$endCursor) { nodes { name } } } }'" \
		"git ls-files | grep '\\.sh\$'" "git diff --stat | grep -v '^\$'" 'git diff > "/tmp/d.$$"' \
		"gh pr list --json title --jq '.[] | select(.title | test(\"^v[0-9]+\$\"))'" \
		"gh repo list" "gh pr --help" "gh issue -h" "gh config get editor" "gh pr close 3" "gh run cancel 5" \
		$'cat <<\'EOF\' | bash\nnpm test\nEOF' 'git log -1 --format=%H "$REF"' 'gh pr view "$PR" --json title' "command -v gh" \
		$'gh pr create --title x --body "$(cat <<\'EOF\'\nQuote: $\'x\' and git push --force.\nEOF\n)"' "git commit -F - <<'EOF'"$'\nmsg\nEOF' \
		'"$CLAUDE_PROJECT_DIR"/.claude/hooks/proof.sh npm test' \
		\
		'gh api "repos/$REPO/pulls/$PR/comments"' "gh pr view --help" \
		"git status && echo ok" "cd sub && git diff --stat" "if git diff --quiet; then echo same; fi" "git show stash@{0}" \
		"git ci -m x" "bash -c 'npm test'" "curl -s https://example.com | head -3" \
		'sleep $((60*5))' 'git log -n $((3+2)) --oneline' "gh api -X GET search/issues -f q=repo:o/r" \
		"gh api repos/o/r/pulls/3/comments -X GET -F per_page=100" 'gh api "repos/$REPO/pulls?state=closed&per_page=100"' "git grep -l foo | head" \
		'command -v "$tool"' 'source "$VENV/bin/activate" && pytest' '"$(go env GOPATH)/bin/golangci-lint" run' "npm install --save-dev gh-pages" \
		"git log --oneline | head -5" "git diff --name-only | grep src | wc -l" "npm test" \
		"git worktree list && sed -n 205,235p src/a.ts" "git log --oneline | sed 's/^/x /'" "gh api repos/o/r/contents/a --jq .content | base64 -d | grep -n name" \
		"git diff --stat && head -c 40 a | od -c | head -3" "git grep -n foo; find . -maxdepth 4 -name '.dev.vars*' -not -path './x/*'" \
		'for n in $(seq 58 74); do echo "== $n"; gh pr view "$n" --json title; done' 'for f in a b; do git add "$f"; done' \
		"git log --format='%h %s' | awk '{print \$1}'" 'for f in a b; do echo "$f"; git show "HEAD:$f" | head -3; done' \
		'cmp .claude/hooks/pre-push.sh "$(git rev-parse --git-path hooks)/pre-push"' \
		$'echo \'{"tool_input":{"command":"git push --force"},"cwd":"\'"$PWD"\'"}\' | .claude/hooks/bash-guard.sh' \
		$'gh pr comment 3 --body "Run \\`npm test\\` first"' $'git commit -m "Rename \\`foo\\` to \\`bar\\`"' \
		$'[[ -f package.json ]] && npm test' $'if [[ -n "$CI" ]]; then echo ci; fi' $'[[ -d node_modules ]] || npm ci' \
		$'git config core.hooksPath' $'git config --get core.editor' $'git config user.name "Process Bot"' \
		$'sleep 30 && gh pr checks 3' $'git log -n $((3+2)) --oneline' \
		$'gh api "repos/$REPO/pulls?state=closed&per_page=100"'; do
		[ -z "$(bash_hook "$c")" ] || { echo "bash-guard refused: $c"; rc=1; }
	done
	# A repo whose pre-push hook isn't the kit's can't push: this one with its hook removed, or another repo's clone.
	git "${g[@]}" clone -q "$d/remote.git" "$d/other" 2> /dev/null
	for c in "cd $d/other && git push origin task" "git -C $d/other push origin task"; do
		out=$(bash_hook "$c")
		grep -q '"permissionDecision": "deny"' <<<"$out" && grep -q 'push-guard.sh' <<<"$out" || { echo "bash-guard allowed a push from a clone with no guard, or didn't name the installer: $c"; rc=1; }
	done
	"$d/work/.claude/hooks/push-guard.sh" "$d/other" > /dev/null
	[ -z "$(bash_hook "cd $d/other && git push origin task")" ] || { echo "bash-guard refused a push from a clone after push-guard.sh guarded it"; rc=1; }
	git -C "$d/other" "${g[@]}" commit -q --allow-empty -m mine
	# The hook guards Claude Code's pushes only (CLAUDECODE set), so set it here: CI runs outside Claude Code.
	CLAUDECODE=1 git -C "$d/other" push origin main > "$tmp/push.log" 2>&1 && { echo "a clone guarded by push-guard.sh pushed its main"; rc=1; }
	rm "$d/work/.git/hooks/pre-push"
	bash_hook "git push origin task" | grep -q '"permissionDecision": "deny"' || { echo "bash-guard allowed a push with the pre-push hook removed"; rc=1; }
	echo '#!/bin/sh' > "$d/work/.git/hooks/pre-push"
	out=$(echo '{}' | CLAUDE_PROJECT_DIR=$d/work "$d/work/.claude/hooks/push-guard.sh")
	[ "$(cat "$d/work/.git/hooks/pre-push")" = '#!/bin/sh' ] || { echo "push-guard replaced the repo's own pre-push hook"; rc=1; }
	echo '{"tool_input": {"command": "git push origin task"}}' | CLAUDE_PROJECT_DIR=$d/work PATH=/nonexistent /bin/bash "$h/bash-guard.sh" > /dev/null 2>&1 &&
		{ echo "bash-guard exited 0 when it couldn't run its tools, so onFailure block wouldn't refuse"; rc=1; }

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

	# The settings' Bash hook, in a checkout with no bash-guard.sh (a branch from before the kit): git and gh writes
	# are refused, and the rest, the way back included, still runs.
	local hookcmd; hookcmd=$(jq -r '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[0].command' "$root/$kitdir/settings.json")
	mkdir -p "$d/bare-checkout"
	settings_hook() { jq -n --arg c "$1" '{tool_input: {command: $c}}' | CLAUDE_PROJECT_DIR=$2 sh -c "$hookcmd" > /dev/null 2>&1; }
	for c in "git switch -" "npm test" "git status"; do
		settings_hook "$c" "$d/bare-checkout" || { echo "with no bash-guard.sh in the checkout, the Bash hook refused: $c"; rc=1; }
	done
	for c in "git push origin task" "gh api -X DELETE repos/o/r/git/refs/heads/main" "git commit --no-verify -m x" \
		"/usr/bin/git push --no-verify origin task" '"git" push origin task' $'git \\\npush origin task' "g''it push origin task"; do
		settings_hook "$c" "$d/bare-checkout" && { echo "with no bash-guard.sh in the checkout, the Bash hook allowed: $c"; rc=1; }
	done
	jq -n '{tool_input: {command: "git push --force origin task"}, cwd: "'"$d/work"'"}' | CLAUDE_PROJECT_DIR=$d/work sh -c "$hookcmd" | grep -q '"permissionDecision": "deny"' ||
		{ echo "the settings' Bash hook doesn't run bash-guard.sh when it's there"; rc=1; }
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
	# REVIEW.md, the PR page in the template (PLAN.md §12).
	[ "$(grep -c . "$s")" -le 60 ] || { echo "the CLAUDE.md sections grew past 60 lines: move procedures to a skill and checks to a hook"; rc=1; }
	grep -q '"mode": "copy".*\|"dest": ".github/pull_request_template.md"' "$kitdir/manifest.json" &&
		jq -e '.files[] | select(.dest == ".github/pull_request_template.md" and .mode == "copy")' "$kitdir/manifest.json" > /dev/null ||
		{ echo "the PR template isn't copy mode, so kit updates don't reach repos"; rc=1; }
	grep -q '"Bash(git push \*)"' <(jq '.permissions.ask' "$kitdir/settings.json") && { echo "git push is still on ask"; rc=1; }
	for want in 'git commit' 'git push' 'gh pr create' 'gh pr ready' 'Skill(verify)'; do
		jq -e --arg w "$want" '.permissions.allow | map(select(contains($w))) | length > 0' "$kitdir/settings.json" > /dev/null || { echo "settings.json doesn't allow $want"; rc=1; }
	done
	# Layer 2 skips drafts, so a PR opened as a draft is never reviewed: open it ready, and hand back only once
	# layer 2 has reviewed the head. A stacked PR is closed, not retargeted, when its base branch is deleted on merge.
	local f
	for want in 'ready for review' 'gh pr ready' 'Reviewed at `<head sha>`' 'cyberdeck/review' 'cyberdeck/security' 'retarget' 'wait-review.sh'; do
		grep -q -F "$want" core/skills/brief/SKILL.md || { echo "the brief's hand-back rule doesn't say: $want"; rc=1; }
	done
	for want in 'ready for review' 'gh pr ready' 'wait-review.sh'; do
		grep -q -F "$want" "$s" || { echo "CLAUDE.md's hand-back step doesn't say: $want"; rc=1; }
	done
	# The ask is said back and agreed before any edit, only the owner's own words are quoted as theirs, and no test is
	# left for the owner (docs/history.md §11).
	for f in "$s" core/skills/brief/SKILL.md; do
		for want in "I'll build" "I won't" 'the written task' "never the owner's job"; do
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
	# A verify driver whose rows failed must not end with a clean line a PR could quote.
	grep -q 'commit <sha> failed' core/skills/make-verify/SKILL.md || { echo "make-verify's driver can print clean after a failing run"; rc=1; }
	# A bare npx in a checkout without node_modules downloads whatever npm package has that name, and runs it.
	grep -q -E '`npx [a-z]' harness/claude-code/skills/setup/SKILL.md && { echo "setup suggests a bare npx command, which can fetch and run an unrelated package: $(grep -o -E '`npx [^`]*`' harness/claude-code/skills/setup/SKILL.md | head -1)"; rc=1; }
	return $rc
}

# Every cyberdeck skill links core/workflow.md, and every relative link in the skills, core/ and the kit resolves, anchors included.
check_links() {
	local rc=0 f want
	want=$(realpath core/workflow.md)
	for f in $(tr '\0' '\n' < "$tmp/files" | grep -E '^(core|harness)/.*/SKILL\.md$'); do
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

# The plugin's hook (hooks/guard-anywhere.sh) in a session started in a parent folder: it runs a guarded repo's own hooks,
# keeps edits and checkout changes out of the shared main checkout, and guards gh calls that name a guarded GitHub repo.
check_anywhere() {
	local rc=0 d=$tmp/anywhere hook=$root/hooks/guard-anywhere.sh out code n=0
	local g=(-c user.name=c -c user.email=c@example.com -c commit.gpgsign=false -c init.defaultBranch=main -c core.hooksPath=/dev/null)
	local repo=$d/parent/app wt=$d/parent/app/.claude/worktrees/t
	mkdir -p "$repo/src" "$repo/.claude" "$d/home" && git -C "$repo" "${g[@]}" init -q || return 1
	cp -R "$root/$kitdir/hooks" "$repo/.claude/hooks"
	printf '#!/bin/sh\necho "$@" >> "%s/formatted"\n' "$d" > "$d/fmt" && chmod +x "$d/fmt"
	sed -e "s|__PROTECTED__|'src/auth*'|" -e "s|__FORMAT__|$d/fmt|" -e "s|__TYPECHECK__|sh -c 'echo planted type error; exit 1'|" "$root/$kitdir/settings.json" > "$repo/.claude/settings.json"
	echo '{"kit_version": "test"}' > "$repo/.claude/cyberdeck.json" && printf '.claude/worktrees/\n' > "$repo/.gitignore" && touch "$repo/src/app.ts"
	git -C "$repo" "${g[@]}" add -A && git -C "$repo" "${g[@]}" commit -q -m init && git -C "$repo" remote add origin https://github.com/Some-Owner/App.git &&
		git -C "$repo" "${g[@]}" worktree add -q -b t "$wt" 2> /dev/null || { echo "couldn't make the test repo"; return 1; }
	# One call to the hook. $1 event, $2 session folder, $3 tool, $4 tool input as JSON, $5 cwd.
	call() { n=$((n + 1)); jq -n --arg e "$1" --arg t "$3" --argjson i "$4" --arg c "${5:-$d/parent}" --arg s "${sid:-s$n}" \
		'{hook_event_name: $e, tool_name: $t, tool_input: $i, cwd: $c, session_id: $s}' |
		HOME=$d/home CYBERDECK_HOME=$d/home TMPDIR=$d CLAUDE_PROJECT_DIR=$2 bash "$hook"; }
	edit() { call PreToolUse "${2:-$d/parent}" Edit "$(jq -n --arg p "$1" '{file_path: $p}')"; }
	bash_call() { call PreToolUse "${3:-$d/parent}" Bash "$(jq -n --arg c "$1" '{command: $c}')" "${2:-$d/parent}"; }
	denied() { grep -q '"permissionDecision": "deny"' <<<"$1"; }

	out=$(edit "$wt/.claude/settings.json"); denied "$out" || { echo "anywhere: allowed an edit to a guarded repo's settings: $out"; rc=1; }
	out=$(edit "$wt/src/auth.ts"); denied "$out" || { echo "anywhere: allowed an edit to the repo's own protected path: $out"; rc=1; }
	out=$(edit "$wt/src/app.ts"); [ -z "$out" ] || { echo "anywhere: refused an edit in the worktree: $out"; rc=1; }
	out=$(edit "$repo/src/app.ts"); denied "$out" && grep -q 'shared checkout' <<<"$out" || { echo "anywhere: allowed an edit in the shared checkout: $out"; rc=1; }
	out=$(edit "$wt/.claude/settings.json" "$wt"); [ -z "$out" ] || { echo "anywhere: ran the repo's hooks in a session started in it: $out"; rc=1; }
	out=$(edit "$d/home/notes.md"); [ -z "$out" ] || { echo "anywhere: acted on a file outside any guarded repo: $out"; rc=1; }
	cmp -s "$root/$kitdir/hooks/pre-push.sh" "$repo/.git/hooks/pre-push" || { echo "anywhere: the first touch didn't install the push guard"; rc=1; }
	grep -q -x 'some-owner/app' "$d/home/repos" 2> /dev/null || { echo "anywhere: didn't list the guarded repo in the registry"; rc=1; }

	local c
	for c in "cd app && git commit -m x" "git -C $repo switch -c other" "cd $repo; git stash" "git -C app branch -D t"; do
		out=$(bash_call "$c"); denied "$out" && grep -q 'shared checkout' <<<"$out" || { echo "anywhere: allowed in the shared checkout: $c"; rc=1; }
	done
	for c in "git -C app fetch origin" "git -C app worktree add .claude/worktrees/u -b u origin/main" "cd app && git status && git log -1" "git -C $wt commit -m x"; do
		out=$(bash_call "$c"); denied "$out" && { echo "anywhere: refused $c: $out"; rc=1; }
	done
	out=$(bash_call "git -C .claude/worktrees/t commit -m x" "$repo"); denied "$out" && { echo "anywhere: refused a commit in the worktree from the main checkout's folder: $out"; rc=1; }
	for c in "cd $wt && gh pr merge 3" "gh pr merge 3 -R Some-Owner/App" "gh api -X PATCH repos/some-owner/app/git/refs/heads/main -f sha=1" 'cd "$X" && git push' "git -C $wt push --no-verify origin t"; do
		out=$(bash_call "$c"); denied "$out" || { echo "anywhere: allowed $c"; rc=1; }
	done
	for c in "gh pr merge 3 -R other/repo" "ls -la" "npm test"; do
		out=$(bash_call "$c"); denied "$out" && { echo "anywhere: refused $c, which names no guarded repo: $out"; rc=1; }
	done

	# One session: told once, formatted after an edit, and kept from stopping while the touched repo's check fails.
	local sid=one
	edit "$wt/src/app.ts" > /dev/null && echo 'x' >> "$wt/src/app.ts"
	out=$(call PostToolUse "$d/parent" Edit "$(jq -n --arg p "$wt/src/app.ts" '{file_path: $p}')")
	grep -q 'guarded repo' <<<"$out" || { echo "anywhere: didn't tell Claude it entered a guarded repo: $out"; rc=1; }
	grep -q "$wt/src/app.ts" "$d/formatted" 2> /dev/null || { echo "anywhere: didn't run the repo's formatter"; rc=1; }
	out=$(call PostToolUse "$d/parent" Edit "$(jq -n --arg p "$wt/src/app.ts" '{file_path: $p}')")
	[ -z "$out" ] || { echo "anywhere: told Claude twice: $out"; rc=1; }
	out=$(call Stop "$d/parent" "" '{}' 2>&1); code=$?
	[ $code -eq 2 ] && grep -q 'planted type error' <<<"$out" || { echo "anywhere: let the session stop with a failing check in a touched repo (exit $code): $out"; rc=1; }
	git -C "$wt" checkout -q -- src/app.ts
	out=$(call Stop "$d/parent" "" '{}' 2>&1) || { echo "anywhere: blocked the stop on a clean tree: $out"; rc=1; }
	sid=two
	out=$(call Stop "$d/parent" "" '{}' 2>&1) || { echo "anywhere: a session that touched nothing was blocked: $out"; rc=1; }

	# A shared checkout left on an old branch, one commit behind origin/main: it may only be brought back, while clean.
	git -C "$repo" update-ref refs/remotes/origin/main "$(git -C "$repo" "${g[@]}" commit-tree 'HEAD^{tree}' -p HEAD -m ahead)" &&
		git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main && git -C "$repo" switch -q -c old || { echo "anywhere: couldn't set up the old branch"; return 1; }
	# The first call there is refused once with the warning, before anything old is read; the next goes through.
	sid=stale1
	out=$(bash_call "cd app && cat CLAUDE.md"); denied "$out" && grep -q 'is on old, 1 commits behind origin/main' <<<"$out" && grep -q 'bring it back first' <<<"$out" ||
		{ echo "anywhere: let the first read in an old shared checkout through with no warning: $out"; rc=1; }
	out=$(bash_call "cd app && cat CLAUDE.md"); denied "$out" && { echo "anywhere: refused a second read after the warning: $out"; rc=1; }
	out=$(call PostToolUse "$d/parent" Bash '{"command": "cd app && cat CLAUDE.md"}')
	grep -q 'guarded repo' <<<"$out" && ! grep -q 'commits behind' <<<"$out" || { echo "anywhere: warned about the old checkout twice: $out"; rc=1; }
	sid=stale2
	out=$(bash_call "git -C $wt status"); denied "$out" && { echo "anywhere: refused a call in a worktree because the shared checkout is old: $out"; rc=1; }
	# A cloud session's checkout is its own: no shared-checkout rules there, but the repo's own hooks still run.
	sid=cloud
	out=$(CLAUDE_CODE_REMOTE=true bash_call "cd app && cat CLAUDE.md"); denied "$out" && { echo "anywhere: refused a cloud session's first read in its own checkout: $out"; rc=1; }
	out=$(CLAUDE_CODE_REMOTE=true edit "$repo/src/app.ts"); denied "$out" && { echo "anywhere: refused a cloud session's edit in its own checkout: $out"; rc=1; }
	out=$(CLAUDE_CODE_REMOTE=true bash_call "cd app && git commit -m x"); denied "$out" && { echo "anywhere: refused a cloud session's commit in its own checkout: $out"; rc=1; }
	out=$(CLAUDE_CODE_REMOTE=true bash_call "git -C app push --no-verify origin old"); denied "$out" || { echo "anywhere: skipped the repo's own hooks in a cloud session"; rc=1; }
	out=$(CLAUDE_CODE_REMOTE=true call PostToolUse "$d/parent" Bash '{"command": "git -C app status"}')
	grep -q 'its own' <<<"$out" && ! grep -q -e 'commits behind' -e 'worktree add' <<<"$out" || { echo "anywhere: told a cloud session to leave its own checkout: $out"; rc=1; }
	sid=three
	out=$(call PostToolUse "$d/parent" Bash '{"command": "git -C app status"}')
	grep -q 'is on old, 1 commits behind origin/main' <<<"$out" && grep -q 'bring it back first' <<<"$out" || { echo "anywhere: didn't say the shared checkout is old: $out"; rc=1; }
	for c in "git -C $repo switch main" "git -C app checkout main" "cd app && git switch main && git pull --ff-only"; do
		out=$(bash_call "$c"); denied "$out" && { echo "anywhere: refused bringing the shared checkout back: $c: $out"; rc=1; }
	done
	for c in "git -C app switch t" "git -C app switch -c x" "git -C app pull" "git -C app pull --ff-only" "git -C app checkout main -- src" \
		"git -c core.hooksPath=/tmp -C app switch main" "cd app && git switch main && git pull --ff-only origin t" "git -C app switch main > /tmp/x"; do
		out=$(bash_call "$c"); denied "$out" && grep -q 'shared checkout' <<<"$out" || { echo "anywhere: allowed in the shared checkout: $c"; rc=1; }
	done
	echo 'x' >> "$repo/src/app.ts"
	out=$(bash_call "git -C app switch main"); denied "$out" || { echo "anywhere: allowed a switch in a shared checkout with uncommitted changes"; rc=1; }
	sid=four
	out=$(call PostToolUse "$d/parent" Bash '{"command": "git -C app status"}')
	grep -q 'has uncommitted changes, so leave it' <<<"$out" || { echo "anywhere: told Claude to bring back a checkout with uncommitted changes: $out"; rc=1; }
	git -C "$repo" checkout -q -- src/app.ts && git -C "$repo" switch -q main && git -C "$repo" merge -q --ff-only origin/main
	sid=five
	out=$(call PostToolUse "$d/parent" Bash '{"command": "git -C app status"}')
	grep -q 'guarded repo' <<<"$out" && ! grep -q 'commits behind' <<<"$out" || { echo "anywhere: called an up-to-date shared checkout old: $out"; rc=1; }

	# Cleaning up after a merged task: branch t is held by origin/main and checked out only in the worktree removed first.
	git -C "$repo" branch m HEAD && git -C "$repo" branch u "$(git -C "$repo" "${g[@]}" commit-tree 'HEAD^{tree}' -p HEAD -m unmerged)" ||
		{ echo "anywhere: couldn't set up the cleanup branches"; return 1; }
	for c in "cd app && git worktree remove .claude/worktrees/t && git branch -D t" "git -C app worktree remove --force $wt && git -C app branch -d t" \
		"git -C app branch -d m"; do
		out=$(bash_call "$c"); denied "$out" && { echo "anywhere: refused cleaning up a merged task: $c: $out"; rc=1; }
	done
	for c in "git -C app branch -D t" "git -C app branch -D u" "git -C app branch -D main" "git -C app worktree remove /tmp/elsewhere && git -C app branch -D t" \
		"git -C app branch -D m u"; do
		out=$(bash_call "$c"); denied "$out" && grep -q 'shared checkout' <<<"$out" || { echo "anywhere: allowed in the shared checkout: $c"; rc=1; }
	done
	return $rc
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
	(cd "$evals/fixtures/sample-app" && find . -path ./node_modules -prune -o -print | sed 's|^\./||') | sort > "$tmp/app-files"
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
