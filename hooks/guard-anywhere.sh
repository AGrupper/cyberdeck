#!/usr/bin/env bash
# The cyberdeck plugin's hook, for PreToolUse, PostToolUse and Stop. Claude Code loads a repo's own hooks only when the
# session starts in that repo, so a session started in a parent folder (~/Projects) would work in a guarded repo with no
# guards. This hook closes that gap from wherever the session started:
# - It works out which repos a call touches: an edit's file, and a Bash call's folder, each `cd`/`pushd` in it and each
#   `git -C`. A repo is guarded when it has the kit's stamp, .claude/cyberdeck.json.
# - For each guarded repo the session didn't start in, it runs the hooks that repo's .claude/settings.json registers for
#   this event and tool, with CLAUDE_PROJECT_DIR set to that repo, as if the session had started there. The first touch
#   also runs the repo's SessionStart hooks (they install the push guard) and tells Claude how to work there.
# - A guarded repo's main checkout is shared by every session started outside it, so there it refuses edits and git
#   commands that change the checkout. Claude works in its own worktree, made from the latest default branch. Two moves
#   stay allowed while the checkout has no uncommitted changes, since they only bring it back: switching to the default
#   branch, and git pull --ff-only on it. When the checkout is off or behind the default branch, a session's first call
#   there is refused once with that warning, unless the call brings it back, so Claude sees it before reading old files.
#   Cleaning up after a merged task stays allowed too: git worktree remove, then git branch -d/-D for a branch that
#   origin/<default branch> already holds and no remaining worktree has checked out.
#   None of this applies in a cloud session (CLAUDE_CODE_REMOTE=true): its checkout is its own, on its own branch, and
#   no other session uses it. The repo's own hooks still run there.
# - A git or gh call that names a guarded GitHub repo (gh -R owner/name) with no local checkout gets the kit's Bash guard
#   from the plugin. A git or gh call whose folder can't be read ($VAR, $(...)) is refused while any repo is guarded.
# - Stop runs the Stop hooks of every guarded repo this session touched.
# Guarded GitHub repos are listed one owner/name per line in ~/.claude/cyberdeck/repos. kit.sh apply adds the repo it
# sets up, and this hook adds each guarded checkout it meets. hooks.json runs this with onFailure "block".
set -uo pipefail

input=$(cat)
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
kit_hooks=$here/../harness/claude-code/skills/setup/kit/hooks
registry=${CYBERDECK_HOME:-$HOME/.claude/cyberdeck}/repos
event=$(jq -r '.hook_event_name // empty' <<<"$input")
tool=$(jq -r '.tool_name // empty' <<<"$input")
sid=$(jq -r '.session_id // "none"' <<<"$input" | tr -c 'A-Za-z0-9_-' _)
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -d "$cwd" ] || cwd=${CLAUDE_PROJECT_DIR:-$PWD}
state=${TMPDIR:-/tmp}/cyberdeck-guard-$sid
touch "$state" "$state.told" "$state.stale" 2> /dev/null || state=/dev/null
brought=

# The top of the checkout holding a folder, symlinks resolved, or nothing.
top() { [ -n "$1" ] && [ -d "$1" ] && (cd -P "$1" 2> /dev/null && git rev-parse --show-toplevel 2> /dev/null); }
guarded() { [ -f "$1/.claude/cyberdeck.json" ] && [ -f "$1/.claude/settings.json" ]; }
main_checkout() { [ "$(git -C "$1" rev-parse --path-format=absolute --git-dir 2> /dev/null)" = "$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2> /dev/null)" ]; }
default_branch() {
	local d; d=$(git -C "$1" symbolic-ref --short -q refs/remotes/origin/HEAD 2> /dev/null); d=${d#origin/}
	echo "${d:-main}"
}
clean() { [ -z "$(git -C "$1" status --porcelain --untracked-files=no 2> /dev/null)" ]; }
# What to say about a shared checkout that is off its default branch or behind it, or nothing when it's current.
stale_note() {
	local def on behind
	def=$(default_branch "$1")
	on=$(git -C "$1" symbolic-ref --short -q HEAD || echo "a detached commit")
	behind=$(git -C "$1" rev-list --count HEAD..origin/"$def" 2> /dev/null || echo 0)
	[ "$on" = "$def" ] && [ "$behind" = 0 ] && return 0
	printf '%s' "The shared checkout $1 is on $on, $behind commits behind origin/$def as last fetched, so its files may be old: read them from origin/$def (git -C $1 show origin/$def:<path>), CLAUDE.md included."
	if clean "$1"; then
		printf '%s' " It has no uncommitted changes, so bring it back first: git -C $1 switch $def, then git -C $1 pull --ff-only."
	else
		printf '%s' " It has uncommitted changes, so leave it as it is and mention it to the owner."
	fi
}
# Whether a git move in a checkout only brings it back to its default branch: "switch <ref>" to that branch, or
# "pull <ref>" (--ff-only, from origin) while on it or right after such a switch ($4), with no uncommitted changes.
safe_move() {
	[ -n "$1" ] && clean "$1" || return 1
	local def; def=$(default_branch "$1")
	case $2 in
	switch) [ "$3" = "$def" ] ;;
	pull) { [ "$4" = "$1" ] || [ "$(git -C "$1" symbolic-ref --short -q HEAD)" = "$def" ]; } && { [ -z "$3" ] || [ "$3" = "$def" ]; } ;;
	*) return 1 ;;
	esac
}
# Whether deleting a local branch only drops a merged task's leftover: not the default branch, already held by
# origin/<default>, and checked out in no worktree but those this command removes first ($3, one folder per line).
safe_branch() {
	[ -n "$1" ] && [ -n "$2" ] || return 1
	local def; def=$(default_branch "$1")
	[ "$2" != "$def" ] && git -C "$1" rev-parse -q --verify "refs/heads/$2" > /dev/null &&
		git -C "$1" merge-base --is-ancestor "refs/heads/$2" "refs/remotes/origin/$def" 2> /dev/null || return 1
	local w
	while IFS= read -r w; do
		[ -n "$w" ] || continue
		w=$(cd -P "$w" 2> /dev/null && pwd -P || echo "$w")
		printf '%s\n' "$3" | grep -q -x -F "$w" || return 1
	done < <(git -C "$1" worktree list --porcelain | awk -v b="branch refs/heads/$2" '/^worktree /{w=substr($0,10)} $0==b{print w}')
	return 0
}
slug() { git -C "$1" remote get-url origin 2> /dev/null | sed -E 's#\.git$##; s#/$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#' | tr '[:upper:]' '[:lower:]'; }
session_root=$(top "${CLAUDE_PROJECT_DIR:-}")
# A cloud session's checkout is its own, so the shared-checkout rules don't apply there.
shared() { [ "${CLAUDE_CODE_REMOTE:-}" != true ] && main_checkout "$1"; }

deny() {
	jq -n --arg why "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
	exit 0
}

# What a Bash command touches, one line each: "D <folder>" for its own folder and each cd/pushd and git -C, each
# relative to the one before; "W <folder>" for a git command that changes the checkout in that folder; "S <folder>
# switch|pull <ref>" for one that may only bring it back to a branch (git switch <ref>, git checkout <ref>, git pull
# --ff-only [origin [<ref>]], with no -c and nothing else on the command); "R <folder> <path>" for git worktree remove
# <path>; "B <folder> <branch>" for git branch -d/-D <branch>; "?" for a folder the shell builds at run time.
bash_dirs() {
	CWD=$cwd perl -e '
		my %write = map { $_ => 1 } qw(commit switch checkout reset stash merge rebase pull cherry-pick revert am restore clean push);
		my $cur = $ENV{CWD}; print "D\t$cur\n";
		my @w = ($ARGV[0] =~ /(?:"[^"]*"|\x27[^\x27]*\x27|[;&|()\n]+|[^\s;&|()]+)/g);
		sub dir { my ($v) = @_; $v =~ s/^(["\x27])(.*)\1$/$2/; return undef if $v =~ /[\$`]/;
			$v =~ s#^~(?=/|$)#$ENV{HOME}#; return $v =~ m#^/# ? $v : "$cur/$v"; }
		for (my $i = 0; $i < @w; $i++) {
			my $k = $w[$i];
			if (($k eq "cd" || $k eq "pushd") && $i < $#w) {
				my $d = dir($w[$i + 1]); if (!defined $d) { print "?\n"; next } print "D\t$d\n"; $cur = $d; next;
			}
			next unless $k eq "git";
			my $at = $cur; my $j = $i + 1; my $opt = 0;
			while ($j < @w && $w[$j] =~ /^-/) {
				if ($w[$j] eq "-C" && $j < $#w) { my $d = dir($w[$j + 1]); if (!defined $d) { print "?\n"; $d = $cur } print "D\t$d\n"; $at = $d; $j += 2; next }
				$opt = 1; $j += ($w[$j] eq "-c") ? 2 : 1;
			}
			next unless $j < @w;
			my $sub = $w[$j];
			my @a; for (my $k = $j + 1; $k < @w && $w[$k] !~ /^[;&|()\n]+$/; $k++) { my $v = $w[$k]; $v =~ s/^(["\x27])(.*)\1$/$2/; push @a, $v }
			my $plain = !$opt && !grep { /[\$`\s<>]/ } @a;
			if ($plain && ($sub eq "switch" || $sub eq "checkout") && @a == 1 && $a[0] !~ /^-/) { print "S\t$at\tswitch\t$a[0]\n"; next }
			if ($plain && $sub eq "worktree" && @a >= 2 && $a[0] eq "remove") {
				my @p = grep { !/^(-f|--force)$/ } @a[1 .. $#a];
				if (@p == 1 && $p[0] !~ /^-/) { my $q = $p[0]; $q =~ s#^~(?=/|$)#$ENV{HOME}#; $q = "$at/$q" unless $q =~ m#^/#; print "R\t$at\t$q\n" }
				next;
			}
			if ($plain && $sub eq "branch" && @a == 2 && $a[0] =~ /^(-d|-D|--delete)$/ && $a[1] !~ /^-/) { print "B\t$at\t$a[1]\n"; next }
			if ($plain && $sub eq "pull" && @a && $a[0] eq "--ff-only" && (@a == 1 || (@a <= 3 && $a[1] eq "origin" && (@a == 2 || $a[2] !~ /^-/)))) { print "S\t$at\tpull\t" . ($a[2] // "") . "\n"; next }
			print "W\t$at\n" if $write{$sub} || ($sub eq "branch" && $j < $#w && $w[$j + 1] =~ /^-[mMdDcCf]/);
		}' "$1"
}

roots=()
add_root() {
	local t; t=$(top "$1") || return 0
	[ -n "$t" ] && guarded "$t" && [ "$t" != "$session_root" ] || return 0
	local r; for r in "${roots[@]+"${roots[@]}"}"; do [ "$r" = "$t" ] && return 0; done
	roots+=("$t")
}

command=
case $event:$tool in
PreToolUse:Edit | PreToolUse:Write | PreToolUse:NotebookEdit | PostToolUse:Edit | PostToolUse:Write | PostToolUse:NotebookEdit)
	path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
	[ -n "$path" ] || exit 0
	case $path in "~/"*) path=$HOME/${path#"~/"} ;; /*) ;; *) path=$cwd/$path ;; esac
	dir=$(dirname "$path")
	until [ -d "$dir" ]; do dir=$(dirname "$dir"); done
	add_root "$dir"
	;;
PreToolUse:Bash | PostToolUse:Bash)
	command=$(jq -r '.tool_input.command // empty' <<<"$input")
	unreadable=0 writes=() back= removed=
	while IFS=$'\t' read -r kind d move ref; do
		case $kind in
		"?") unreadable=1 ;;
		D) add_root "$d" ;;
		W) add_root "$d"; writes+=("$(top "$d")") ;;
		S)
			add_root "$d"; t=$(top "$d")
			if safe_move "$t" "$move" "$ref" "$back"; then brought+=$t$'\n'; [ "$move" = switch ] && back=$t; else writes+=("$t"); fi
			;;
		R)
			add_root "$d"
			[ -d "$move" ] && removed+=$(cd -P "$move" 2> /dev/null && pwd -P)$'\n'
			;;
		B)
			add_root "$d"; t=$(top "$d")
			safe_branch "$t" "$move" "$removed" || writes+=("$t")
			;;
		esac
	done < <(bash_dirs "$command")
	mentions_git=0
	grep -q -E '(^|[^[:alnum:]_.-])(git|gh)([[:space:]]|$)' <<<"$command" && mentions_git=1
	if [ "$event" = PreToolUse ] && [ $mentions_git = 1 ] && [ -s "$registry" ]; then
		[ $unreadable = 0 ] || deny "cyberdeck: this git or gh command works in a folder the shell builds at run time, so the guard can't tell whether it's a guarded repo. Write the folder as a plain path."
		if [ ${#roots[@]} -eq 0 ] && ! guarded "${session_root:-/nonexistent}"; then
			lower=$(tr '[:upper:]' '[:lower:]' <<<"$command")
			while IFS= read -r name; do
				[ -n "$name" ] && grep -q -F "$name" <<<"$lower" || continue
				out=$(printf '%s' "$input" | CLAUDE_PROJECT_DIR=$cwd "$kit_hooks/bash-guard.sh" 2>&1); code=$?
				[ $code -eq 0 ] && ! grep -q '"permissionDecision": *"deny"' <<<"$out" && break
				reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$out" 2> /dev/null)
				deny "cyberdeck ($name): ${reason:-$out}"
			done < "$registry"
		fi
	fi
	;;
Stop:*)
	while IFS= read -r t; do [ -n "$t" ] && [ -d "$t" ] && guarded "$t" && roots+=("$t"); done < "$state"
	;;
*) exit 0 ;;
esac
[ ${#roots[@]} -gt 0 ] || exit 0

# The hooks a guarded repo registers for an event and tool, one JSON object per line.
hooks_for() {
	jq -c --arg e "$2" --arg t "$3" '.hooks[$e] // [] | .[]
		| select((.matcher // "") as $m | $m == "" or $m == "*" or $e == "SessionStart" and ("startup" | test("^(" + $m + ")$")) or ($t | test("^(" + $m + ")$")))
		| .hooks[] | select(.type == "command")' "$1/.claude/settings.json" 2> /dev/null
}

blocked=()
for root in "${roots[@]}"; do
	name=$(basename "$root")
	if [ "$event" = PreToolUse ]; then
		if ! grep -q -x -F "$root" "$state"; then
			echo "$root" >> "$state"
			s=$(slug "$root")
			if [ -n "$s" ] && ! grep -q -x -F "$s" "$registry" 2> /dev/null; then
				mkdir -p "$(dirname "$registry")" && echo "$s" >> "$registry"
			fi
			while IFS= read -r h; do
				(cd "$root" && echo '{"hook_event_name":"SessionStart","source":"startup"}' |
					CLAUDE_PROJECT_DIR=$root bash -c "$(jq -r .command <<<"$h")" > /dev/null 2>&1)
			done < <(hooks_for "$root" SessionStart "")
		fi
		if shared "$root"; then
			wt="git -C $root fetch origin, then git -C $root worktree add .claude/worktrees/<task> -b <task> origin/<default branch>, and work there"
			# The first call this session makes in an old shared checkout is refused once, unless it brings the checkout
			# back, so the warning arrives before Claude reads old files there (a notice after the call comes too late).
			if [ "$state" != /dev/null ] && ! grep -q -x -F "$root" "$state.stale" && ! printf '%s' "$brought" | grep -q -x -F "$root"; then
				note=$(stale_note "$root")
				if [ -n "$note" ]; then
					echo "$root" >> "$state.stale"
					blocked+=("$name: this first call there is refused once, so you see this before reading anything old. $note Then run your call again, reading from origin/$(default_branch "$root") or your own worktree.")
				fi
			fi
			case $tool in
			Edit | Write | NotebookEdit)
				blocked+=("$name: $root is this repo's shared checkout, which other sessions use too, so edit nothing in it. Make your own worktree: $wt.")
				;;
			Bash)
				if printf '%s\n' "${writes[@]+"${writes[@]}"}" | grep -q -x -F "$root"; then
					blocked+=("$name: $root is this repo's shared checkout, which other sessions use too, so this git command can't change it. Reading and git fetch are fine, and so is bringing it back while it has no uncommitted changes: git -C $root switch $(default_branch "$root"), then git -C $root pull --ff-only. So is cleaning up a merged task: git -C $root worktree remove <its folder>, then git -C $root branch -D <its branch>, once origin/$(default_branch "$root") holds it (fetch first). Make your own worktree: $wt.")
				fi
				;;
			esac
		fi
	fi
	while IFS= read -r h; do
		cmd=$(jq -r .command <<<"$h")
		fail=$(jq -r '.onFailure // "continue"' <<<"$h")
		out=$(cd "$root" && printf '%s' "$input" | CLAUDE_PROJECT_DIR=$root bash -c "$cmd" 2> "$state.err"); code=$?
		err=$(cat "$state.err" 2> /dev/null)
		if [ $code -eq 2 ]; then
			blocked+=("$name: ${err:-its hook refused this}")
		elif [ $code -eq 0 ]; then
			reason=$(jq -r 'select(.hookSpecificOutput.permissionDecision? == "deny") | .hookSpecificOutput.permissionDecisionReason // "refused"' <<<"$out" 2> /dev/null)
			[ -z "$reason" ] || blocked+=("$name: $reason")
		elif [ "$event" = PreToolUse ] && [ "$fail" = block ]; then
			blocked+=("$name: its hook \`$cmd\` couldn't run (exit $code), so the call is refused. ${err}")
		fi
	done < <(hooks_for "$root" "$event" "$tool")
done

if [ ${#blocked[@]} -gt 0 ]; then
	msg=$(printf 'cyberdeck guard, %s\n' "${blocked[@]}")
	[ "$event" = PreToolUse ] && deny "$msg"
	echo "$msg" >&2
	exit 2
fi

if [ "$event" = PostToolUse ]; then
	told=()
	for root in "${roots[@]}"; do
		grep -q -x -F "$root" "$state.told" && continue
		echo "$root" >> "$state.told"
		told+=("$root")
	done
	if [ ${#told[@]} -gt 0 ]; then
		if [ "${CLAUDE_CODE_REMOTE:-}" = true ]; then
			ctx="cyberdeck: ${told[*]} is a guarded repo. Its own hooks run on every call there, through the cyberdeck plugin. Follow its CLAUDE.md. This cloud session's checkout is its own: work in it, on its own branch. The owner merges and deploys."
		else
			ctx="cyberdeck: ${told[*]} is a guarded repo. Its own hooks run on every call there, through the cyberdeck plugin. Follow its CLAUDE.md, read from your own worktree: never work in the repo's shared checkout. Start with git fetch origin, then git worktree add .claude/worktrees/<task> -b <task> origin/<default branch>. The owner merges and deploys."
		fi
		for root in "${told[@]}"; do
			shared "$root" && ! grep -q -x -F "$root" "$state.stale" || continue
			note=$(stale_note "$root")
			[ -z "$note" ] || ctx="$ctx $note"
		done
		jq -n --arg c "$ctx" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $c}}'
	fi
fi
exit 0
