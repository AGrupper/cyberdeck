#!/usr/bin/env bash
# cyberdeck push guard: the git pre-push hook. push-guard.sh installs it as the repo's .git/hooks/pre-push.
# Git runs it with the refs actually being pushed, so a bare push, a refspec and a script are all covered.
# It allows only a fast-forward push of the current branch to the same branch name, and never the default branch.
# It refuses: the default branch (main, master or the remote's HEAD), any other branch, a tag, a delete and a force-push.
# It stops a slip by a cooperative agent. `git push --no-verify` skips it, so the kit's Bash hook refuses that flag.
set -uo pipefail

remote=${1:-origin}
refuse() {
	echo "cyberdeck push guard: refused. $1" >&2
	echo "Push only your own task branch: git push $remote HEAD. The owner merges into the default branch." >&2
	exit 1
}

branch=$(git symbolic-ref -q --short HEAD) || refuse "HEAD isn't on a branch. Switch to a task branch first."
defaults=" main master "
head=$(git symbolic-ref -q --short "refs/remotes/$remote/HEAD" 2> /dev/null) && defaults+="${head#"$remote"/} "
case $defaults in *" $branch "*) refuse "You're on $branch, the default branch. Make a task branch (git switch -c <name>) and push that." ;; esac

pushed=0
while read -r lref lsha rref rsha; do
	[ -n "$lref" ] || continue
	pushed=1
	case $rref in refs/tags/*) refuse "It pushes the tag ${rref#refs/tags/}. Only the owner tags." ;; esac
	[[ $lsha =~ ^0+$ ]] && refuse "It deletes $rref on $remote."
	[ "$rref" = "refs/heads/$branch" ] || refuse "It pushes to $rref, and you're on $branch. Push only the branch you're on, to the same name."
	if ! [[ $rsha =~ ^0+$ ]]; then
		git cat-file -e "$rsha^{commit}" 2> /dev/null || refuse "$remote's $rref has commits you don't have. Fetch and look at them first."
		git merge-base --is-ancestor "$rsha" "$lsha" || refuse "It would rewrite $rref on $remote (a force-push). Add a commit on top instead."
	fi
done
[ $pushed = 1 ] || exit 0
exit 0
