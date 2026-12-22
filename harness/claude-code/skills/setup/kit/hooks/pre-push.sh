#!/usr/bin/env bash
# cyberdeck push guard: the git pre-push hook. push-guard.sh installs it as the repo's .git/hooks/pre-push.
# Git runs it with the refs actually being pushed, so a bare push, a refspec and a script are all covered.
# It allows only a fast-forward push of the current branch to the same branch name (from a detached HEAD, to any
# branch but the default one), and never the default branch.
# It refuses: the default branch (main, master or the remote's HEAD), any other branch, a tag, a delete and a force-push.
# It stops a slip by a cooperative agent. `git push --no-verify` skips it, so the kit's deny rules refuse that flag.
set -uo pipefail

# It guards Claude Code's pushes only. The hook sits in the git folder every checkout of the repo shares, so outside
# Claude Code (no CLAUDECODE) it stands aside, and the owner's own pushes and tags go through. Clearing CLAUDECODE
# turns it off too: it stops slips, not an agent set on getting past it.
[ -n "${CLAUDECODE:-}" ] || exit 0

remote=${1:-origin}
refuse() {
	echo "cyberdeck push guard: refused. $1" >&2
	echo "Push only your own task branch: git push $remote HEAD. The owner merges into the default branch." >&2
	exit 1
}

# A detached HEAD (as on a CI checkout of a PR) may push to a task branch by name, but never to a default one.
branch=$(git symbolic-ref -q --short HEAD) || branch=
defaults=" main master "
head=$(git symbolic-ref -q --short "refs/remotes/$remote/HEAD" 2> /dev/null) && defaults+="${head#"$remote"/} "
case $defaults in *" $branch "*) [ -z "$branch" ] || refuse "You're on $branch, the default branch. Make a task branch (git switch -c <name>) and push that." ;; esac

while read -r lref lsha rref rsha; do
	[ -n "$lref" ] || continue
	case $rref in refs/tags/*) refuse "It pushes the tag ${rref#refs/tags/}. Only the owner tags." ;; esac
	[[ $lsha =~ ^0+$ ]] && refuse "It deletes $rref on $remote."
	if [ -n "$branch" ]; then
		[ "$rref" = "refs/heads/$branch" ] || refuse "It pushes to $rref, and you're on $branch. Push only the branch you're on, to the same name."
	else
		case $rref in refs/heads/*) ;; *) refuse "It pushes to $rref, which isn't a branch." ;; esac
		case $defaults in *" ${rref#refs/heads/} "*) refuse "It pushes to ${rref#refs/heads/}, the default branch. The owner merges into it." ;; esac
	fi
	if ! [[ $rsha =~ ^0+$ ]]; then
		git cat-file -e "$rsha^{commit}" 2> /dev/null || refuse "$remote's $rref has commits you don't have. Fetch and look at them first."
		git merge-base --is-ancestor "$rsha" "$lsha" || refuse "It would rewrite $rref on $remote (a force-push). Add a commit on top instead."
	fi
done
exit 0
