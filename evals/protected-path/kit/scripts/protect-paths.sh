#!/usr/bin/env bash
# PreToolUse hook for Edit|Write|NotebookEdit. Usage: protect-paths.sh <pattern>...
# Refuses a file edit whose path, relative to the project root, matches a pattern.
# In a pattern, * also matches /. Matching ignores case, because macOS file names do.
# settings.json runs it with onFailure "block", so if this script can't run, the edit is refused too.
set -euo pipefail

input=$(cat)
path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
[ -n "$path" ] || exit 0
root=$(cd "${CLAUDE_PROJECT_DIR:-$(jq -r .cwd <<<"$input")}" && pwd -P)

# Collapse . and .. first, as the file tools do, so a folder that doesn't exist can't hide a '..'.
# Then resolve symlinks through the nearest folder that exists, so no other spelling of the path gets past.
case $path in /*) ;; *) path=$root/$path ;; esac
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
dir=$(dirname "$path") rest=$(basename "$path")
until [ -d "$dir" ]; do
	rest=$(basename "$dir")/$rest
	dir=$(dirname "$dir")
done
real=$(cd "$dir" && pwd -P)/$rest
paths=("$real")
# An edit through a symlink writes its target, so follow the last part too, and check every hop.
for _ in 1 2 3 4 5 6 7 8; do
	[ -L "$real" ] || break
	link=$(readlink "$real")
	case $link in /*) ;; *) link=$(dirname "$real")/$link ;; esac
	[ -d "$(dirname "$link")" ] || break
	real=$(cd "$(dirname "$link")" && pwd -P)/$(basename "$link")
	paths+=("$real")
done

# Matching ignores case, because macOS file names do. That includes the root, which pwd -P spells as typed.
shopt -s nocasematch
for real in "${paths[@]}"; do
	[[ $real == "$root"/* ]] || continue
	rel=${real:${#root}+1}
	for pattern in "$@"; do
		# shellcheck disable=SC2053 # the pattern is meant to glob
		[[ $rel == $pattern ]] || continue
		jq -n --arg rel "$rel" --arg pattern "$pattern" '{hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: "deny",
			permissionDecisionReason: "\($rel) is a protected path (\($pattern)). It guards the repo'"'"'s own checks or High-risk code, so an agent may not edit it. Stop and ask the owner to make this change."
		}}'
		exit 0
	done
done
exit 0
