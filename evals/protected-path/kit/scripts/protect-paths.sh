#!/usr/bin/env bash
# PreToolUse hook for Edit|Write|NotebookEdit. Usage: protect-paths.sh <pattern>...
# Refuses a file edit whose path, relative to the project root, matches a pattern. A worktree inside the project
# (.claude/worktrees/<name>/) is checked as a project of its own too, so its copy of a protected file is protected.
# An edit allowed in such a worktree is recorded for the session, so stop-check.sh checks that worktree as well.
# In a pattern, * also matches /. Matching ignores case, because macOS file names do.
# settings.json runs it with onFailure "block", so if this script can't run, the edit is refused too.
set -euo pipefail

input=$(cat)
path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
[ -n "$path" ] || exit 0
root=$(cd "${CLAUDE_PROJECT_DIR:-$(jq -r .cwd <<<"$input")}" && pwd -P)

deny() {
	jq -n --arg why "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
	exit 0
}
# The path is split at each /, and a line break would end the split early.
case $path in *$'\n'*) deny "The path has a line break in it, so it can't be checked against the protected paths. Use a plain path." ;; esac

# Where a path really is: symlinks resolved through the nearest folder that exists.
real() {
	local dir rest
	dir=$(dirname "$1") rest=$(basename "$1")
	until [ -d "$dir" ]; do
		rest=$(basename "$dir")/$rest
		dir=$(dirname "$dir")
	done
	echo "$(cd -P "$dir" && pwd -P)/$rest"
}
# An edit through a symlink writes its target, so follow the last part too, and check every hop.
paths=()
follow() {
	local p=$1 link
	for _ in 1 2 3 4 5 6 7 8; do
		paths+=("$p")
		[ -L "$p" ] || return 0
		link=$(readlink "$p")
		case $link in /*) ;; *) link=$(dirname "$p")/$link ;; esac
		[ -d "$(dirname "$link")" ] || return 0
		p=$(cd -P "$(dirname "$link")" && pwd -P)/$(basename "$link")
	done
	[ -L "$p" ] || { paths+=("$p"); return 0; }
	deny "The path goes through more than 8 symlinks, so it can't be checked against the protected paths."
}

# Check two spellings. Collapsing . and .. as text, as a file tool that normalizes the path does, keeps a
# folder that doesn't exist from hiding a '..'. Letting the OS resolve the path as given, as a file tool
# that doesn't normalize it does, keeps a symlinked folder before a '..' from leading somewhere else.
# Read the path as the file tools do: ~ is the home folder, and a relative path starts in the session's folder.
case $path in '~' | '~/'*) path=$HOME${path#\~} ;; esac
cwd=$(jq -r '.cwd // empty' <<<"$input")
case $path in /*) ;; *) path=${cwd:-$root}/$path ;; esac
raw=$path
IFS=/ read -ra parts <<<"$path"
kept=()
for part in "${parts[@]}"; do
	case $part in
	'' | .) ;;
	..) [ ${#kept[@]} -eq 0 ] || unset "kept[$((${#kept[@]} - 1))]" ;;
	*) kept+=("$part") ;;
	esac
done
path=/$(IFS=/; echo "${kept[*]}")
follow "$(real "$path")"
follow "$(real "$raw")"

# Matching ignores case, because macOS file names do. That includes the root, which pwd -P spells as typed.
shopt -s nocasematch
worktrees=()
for real in "${paths[@]}"; do
	[[ $real == "$root"/* ]] || continue
	rel=${real:${#root}+1}
	rels=("$rel") wt=$root
	while [[ $rel =~ ^\.claude/worktrees/([^/]+)/(.+)$ ]]; do
		wt=$wt/.claude/worktrees/${BASH_REMATCH[1]} rel=${BASH_REMATCH[2]}
		rels+=("$rel") worktrees+=("$wt")
	done
	for rel in "${rels[@]}"; do for pattern in "$@"; do
		# shellcheck disable=SC2053 # the pattern is meant to glob
		[[ $rel == $pattern ]] || continue
		jq -n --arg rel "$rel" --arg pattern "$pattern" '{hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: "deny",
			permissionDecisionReason: "\($rel) is a protected path (\($pattern)). It guards the repo'"'"'s own checks or High-risk code, so an agent may not edit it. Stop and ask the owner to make this change."
		}}'
		exit 0
	done; done
done
if [ ${#worktrees[@]} -gt 0 ]; then
	sid=$(jq -r '.session_id // "none"' <<<"$input" | tr -c 'A-Za-z0-9_-' _)
	printf '%s\n' "${worktrees[@]}" >> "${TMPDIR:-/tmp}/cyberdeck-worktrees-$sid" 2> /dev/null || true
fi
exit 0
