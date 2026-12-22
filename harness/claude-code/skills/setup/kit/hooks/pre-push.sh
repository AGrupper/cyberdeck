#!/usr/bin/env bash
# cyberdeck push guard: the git pre-push hook. push-guard.sh installs it as the repo's .git/hooks/pre-push.
# Git runs it with the refs actually being pushed, so a bare push, a refspec and a script are all covered.
# It allows only a fast-forward push of the current branch to the same branch name (from a detached HEAD, to any
# branch but the default one), and never the default branch.
# It refuses: the default branch (main, master or the remote's HEAD), any other branch, a tag, a delete and a force-push.
# It also refuses a change to a protected file that was already on the default branch: the patterns settings.json gives
# protect-paths.sh. That hook sees only the file tools, and cloud sessions have no sandbox to stop a Bash edit. A file that
# matches the kit's stamp was written by setup, so it passes.
# It stops a slip by a cooperative agent. `git push --no-verify` skips it, so the kit's deny rules refuse that flag.
set -uo pipefail

# It guards Claude Code's pushes only. The hook sits in the git folder every checkout of the repo shares, so outside
# Claude Code (no CLAUDECODE) it stands aside, and the owner's own pushes and tags go through. Clearing CLAUDECODE
# turns it off too: it stops slips, not an agent set on getting past it.
[ -n "${CLAUDECODE:-}" ] || exit 0

remote=${1:-origin}
# A push by URL names no remote, so use the one that has this URL, or else origin.
if ! git config --get "remote.$remote.url" > /dev/null; then
	known=origin
	for r in $(git remote); do [ "$(git config --get "remote.$r.url")" != "$remote" ] || known=$r; done
	remote=$known
fi
refuse() {
	echo "cyberdeck push guard: refused. $1" >&2
	echo "Push only your own task branch: git push $remote HEAD. The owner merges into the default branch." >&2
	exit 1
}

# A detached HEAD (as on a CI checkout of a PR) may push to a task branch by name, but never to a default one.
branch=$(git symbolic-ref -q --short HEAD) || branch=
# "live" is the branch a host deploys from, when the project has one. Only the owner's merge moves it.
defaults=" main master live "
head=$(git symbolic-ref -q --short "refs/remotes/$remote/HEAD" 2> /dev/null) && head=${head#"$remote"/} && defaults+="$head "
case $defaults in *" $branch "*) [ -z "$branch" ] || refuse "You're on $branch, which only the owner's merge moves. Make a task branch (git switch -c <name>) and push that." ;; esac

sha() { if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi | cut -d' ' -f1; }
# Prints each protected file the push changes, against both the default branch and what the remote branch already has, so
# neither the owner's own edit on the PR nor a merge of the default branch counts. When it can't compare, in a repo with
# the kit's settings, it says so and returns 1. Args: local sha, remote sha.
protected_changes() {
	local base= d patterns pattern f stamp want changed
	git cat-file -e "$1:.claude/cyberdeck.json" 2> /dev/null || return 0
	command -v jq > /dev/null || { echo "jq isn't installed"; return 1; }
	for d in ${head:-} main master; do base=$(git merge-base "$1" "refs/remotes/$remote/$d" 2> /dev/null) && break; done
	# With no branch on the remote yet, this is the repo's first push.
	[ -n "$base" ] || [ -n "$(git for-each-ref "refs/remotes/$remote")" ] || return 0
	[ -n "$base" ] || { echo "there's no shared history with $remote's default branch here (git fetch --unshallow $remote, or git fetch $remote <default branch>:refs/remotes/$remote/<default branch>)"; return 1; }
	patterns=$(git show "$base:.claude/settings.json" 2> /dev/null | jq -r '.hooks.PreToolUse[]?.hooks[]?.command // empty' 2> /dev/null | grep protect-paths | grep -o "'[^']*'" | tr -d "'")
	[ -n "$patterns" ] || return 0
	stamp=$(git show "$1:.claude/cyberdeck.json" 2> /dev/null)
	changed=$(git -c core.quotePath=false diff --name-only --no-renames --diff-filter=MDT "$base" "$1")
	[[ $2 =~ ^0+$ ]] || changed=$(grep -F -x -f <(git -c core.quotePath=false diff --name-only --no-renames "$2" "$1") <<<"$changed")
	shopt -s nocasematch
	while IFS= read -r f; do
		[ -n "$f" ] && [ "$f" != .claude/cyberdeck.json ] || continue
		while IFS= read -r pattern; do
			# shellcheck disable=SC2053 # the pattern is meant to glob
			[[ $f == $pattern ]] || continue
			want=$(jq -r --arg f "$f" '.files[$f] // .merged[$f] // empty' <<<"$stamp" 2> /dev/null)
			if git cat-file -e "$1:$f" 2> /dev/null; then
				[ -n "$want" ] && [ "$(git show "$1:$f" | sha)" = "$want" ] &&
					[ "$(git ls-tree "$1" -- "$f" | cut -d' ' -f1)" = "$(git ls-tree "$base" -- "$f" | cut -d' ' -f1)" ] || echo "$f"
			else
				# Setup retires a kit file: the old stamp lists it and the new one doesn't.
				[ -z "$want" ] && git show "$base:.claude/cyberdeck.json" 2> /dev/null | jq -e --arg f "$f" '.files[$f]' > /dev/null 2>&1 || echo "$f"
			fi
			break
		done <<<"$patterns"
	done <<<"$changed"
	shopt -u nocasematch
}

while read -r lref lsha rref rsha; do
	[ -n "$lref" ] || continue
	case $rref in refs/tags/*) refuse "It pushes the tag ${rref#refs/tags/}. Only the owner tags." ;; esac
	[[ $lsha =~ ^0+$ ]] && refuse "It deletes $rref on $remote."
	if [ -n "$branch" ]; then
		[ "$rref" = "refs/heads/$branch" ] || refuse "It pushes to $rref, and you're on $branch. Push only the branch you're on, to the same name."
	else
		case $rref in refs/heads/*) ;; *) refuse "It pushes to $rref, which isn't a branch." ;; esac
		case $defaults in *" ${rref#refs/heads/} "*) refuse "It pushes to ${rref#refs/heads/}, which only the owner's merge moves." ;; esac
	fi
	if ! [[ $rsha =~ ^0+$ ]]; then
		git cat-file -e "$rsha^{commit}" 2> /dev/null || refuse "$remote's $rref has commits you don't have. Fetch and look at them first."
		git merge-base --is-ancestor "$rsha" "$lsha" || refuse "It would rewrite $rref on $remote (a force-push). Add a commit on top instead."
	fi
	locked=$(protected_changes "$lsha" "$rsha") || refuse "It can't check the protected files: $locked."
	locked=$(paste -s -d ' ' - <<<"$locked")
	if [ -n "$locked" ]; then
		echo "cyberdeck push guard: refused. It changes protected files: $locked" >&2
		echo "They guard the repo's own checks. Put them back (git checkout <default branch> -- <file>), and ask the owner for that edit instead." >&2
		exit 1
	fi
done
exit 0
