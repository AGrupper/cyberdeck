#!/usr/bin/env bash
# Copies the cyberdeck kit into a target repo and keeps it updated, without overwriting the repo's own edits.
#
#   kit.sh plan  <repo> [--with group,...] [--skip dest]...                   show what apply would do, with a diff per changed file
#   kit.sh apply <repo> [--with group,...] [--skip dest]... [--confirm dest]... write new and updated files, and refresh the stamp
#   kit.sh put   <repo> <dest> <file>                          install a file setup merged by hand (JSON is validated)
#
# The stamp, <repo>/.claude/cyberdeck.json, records the kit version, the groups installed,
# and the sha256 of each copy-mode file as apply last wrote it. A file whose hash no longer matches was
# edited in the repo, so apply keeps it unless its dest is named with --confirm.
# --skip leaves out a copy-mode file the repo doesn't use, such as the format hook in a repo with no formatter.
# The stamp keeps the list, so later runs skip it too.
# A copy-mode file the stamp lists but the kit no longer ships is retired: apply deletes it when the repo hasn't
# edited it, and otherwise keeps it and says so.
set -euo pipefail

skill=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
kit=$skill/kit
manifest=$kit/manifest.json
plugin_json=$skill/../../../../.claude-plugin/plugin.json

die() { echo "kit.sh: $*" >&2; exit 2; }
sha() { if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

cmd=${1:-} repo=${2:-}
[ -n "$cmd" ] && [ -n "$repo" ] || die "usage: kit.sh plan|apply|put <repo> ..."
[ -d "$repo" ] || die "no such repo folder: $repo"
repo=$(cd "$repo" && pwd)
shift 2
stamp=$repo/.claude/cyberdeck.json

if [ "$cmd" = put ]; then
	[ $# -eq 2 ] || die "usage: kit.sh put <repo> <dest> <file>"
	dest=$1 file=$2
	jq -e --arg d "$dest" '.files[] | select(.dest == $d and .mode == "merge")' "$manifest" > /dev/null ||
		die "$dest isn't a merge-mode kit file"
	case $dest in *.json) jq -e 'type == "object"' "$file" > /dev/null 2>&1 || die "$file isn't a JSON object" ;; esac
	grep -q '__[A-Z_]*__' "$file" && die "$file still has a __PLACEHOLDER__: $(grep -o '__[A-Z_]*__' "$file" | sort -u | paste -s -d ' ' -)"
	mkdir -p "$(dirname "$repo/$dest")"
	cp "$file" "$repo/$dest"
	# The stamp records it, so the pre-push hook can tell a file setup wrote from an agent's own edit.
	if [ -f "$stamp" ]; then
		new=$(jq --arg d "$dest" --arg h "$(sha "$repo/$dest")" '.merged[$d] = $h' "$stamp") && printf '%s\n' "$new" > "$stamp"
	fi
	echo "installed $dest"
	exit 0
fi
[ "$cmd" = plan ] || [ "$cmd" = apply ] || die "unknown command: $cmd"

groups=core confirm=() skip=()
while [ $# -gt 0 ]; do
	case $1 in
	--with) groups="$groups,${2:?--with needs a value}"; shift 2 ;;
	--confirm) confirm+=("${2:?--confirm needs a dest}"); shift 2 ;;
	--skip) skip+=("${2:?--skip needs a dest}"); shift 2 ;;
	*) die "unknown option: $1" ;;
	esac
done
if [ -f "$stamp" ]; then
	jq empty "$stamp" 2> /dev/null || die "$stamp isn't valid JSON; fix or delete it first"
	groups="$groups,$(jq -r '.groups // [] | join(",")' "$stamp")"
	while IFS= read -r d; do [ -n "$d" ] && skip+=("$d"); done < <(jq -r '.skip // [] | .[]' "$stamp")
fi
for d in "${skip[@]+"${skip[@]}"}"; do
	jq -e --arg d "$d" '.files[] | select(.dest == $d and .mode == "copy")' "$manifest" > /dev/null || die "--skip $d: only a copy-mode kit file can be skipped"
done
# Earlier kits had a "parallel" group. Its files are core now.
groups=$(tr ',' '\n' <<<"$groups" | { grep -v -x parallel || true; } | paste -s -d , -)
merged_json=$([ -f "$stamp" ] && jq '.merged // {}' "$stamp" || echo '{}')
skip_json=$(printf '%s\n' "${skip[@]+"${skip[@]}"}" | { grep -v '^$' || true; } | sort -u | jq -R . | jq -s .)
groups_json=$(tr ',' '\n' <<<"$groups" | grep -v '^$' | sort -u | jq -R . | jq -s .)
bad=$(jq -r --argjson g "$groups_json" '($g - ([.files[].group] | unique))[]' "$manifest")
[ -z "$bad" ] || die "unknown group: $bad"
version=$(jq -r .version "$plugin_json")
stamped() { [ -f "$stamp" ] && jq -r --arg d "$1" '.files[$d] // empty' "$stamp" || true; }
skipped() { jq -e --arg d "$1" 'index($d)' <<<"$skip_json" > /dev/null; }
confirmed() { local c; for c in "${confirm[@]+"${confirm[@]}"}"; do [ "$c" = "$1" ] && return 0; done; return 1; }

# One line per file the chosen groups install: status, mode, src, dest.
# copy:  new | current | update (kit changed, repo didn't) | edited (repo changed it) | removed (repo deleted it) | skipped
# seed:  new | kept
# merge: merge (setup merges it by hand, then installs it with `put`)
statuses() {
	jq -r --argjson g "$groups_json" '.files[] | select(.group as $x | $g | index($x)) | [.mode, .src, .dest] | @tsv' "$manifest" |
		while IFS=$'\t' read -r mode src dest; do
			local have=$repo/$dest want=$kit/$src status
			case $mode in
			merge) status=merge ;;
			seed) if [ -e "$have" ]; then status=kept; else status=new; fi ;;
			copy)
				local old
				if skipped "$dest"; then
					printf '%s\t%s\t%s\t%s\n' skipped "$mode" "$src" "$dest"
					continue
				fi
				old=$(stamped "$dest")
				if [ ! -e "$have" ]; then
					if [ -n "$old" ]; then status=removed; else status=new; fi
				elif [ "$(sha "$have")" = "$(sha "$want")" ]; then
					status=current
				elif [ -n "$old" ] && [ "$(sha "$have")" = "$old" ]; then
					status=update
				else
					status=edited
				fi
				;;
			esac
			printf '%s\t%s\t%s\t%s\n' "$status" "$mode" "$src" "$dest"
		done
}

# Copy-mode files an earlier kit wrote that this kit no longer ships, one dest per line.
retired() {
	[ -f "$stamp" ] || return 0
	jq -r --slurpfile m "$manifest" '.files // {} | keys[] | select(. as $d | [$m[0].files[].dest] | index($d) | not)' "$stamp"
}

if [ "$cmd" = plan ]; then
	echo "kit $version into $repo (groups: $(jq -r 'join(", ")' <<<"$groups_json"))"
	while IFS= read -r dest; do [ -n "$dest" ] && printf '%-8s %s\n' retired "$dest"; done < <(retired)
	waiting=0
	while IFS=$'\t' read -r status mode src dest; do
		printf '%-8s %s\n' "$status" "$dest"
		case $status in
		update | edited | merge)
			[ -e "$repo/$dest" ] && { diff -u --label "$dest (repo)" --label "$dest (kit $version)" "$repo/$dest" "$kit/$src" | sed 's/^/    /' || true; }
			;;
		esac
		case $status in edited | removed) waiting=$((waiting + 1)) ;; esac
	done < <(statuses)
	echo "needs the owner's yes before apply replaces it: $waiting (pass --confirm <dest> for each)"
	exit 0
fi

# apply
mkdir -p "$repo/.claude"
files_json='{}'
while IFS= read -r dest; do
	[ -n "$dest" ] || continue
	if [ ! -e "$repo/$dest" ]; then
		:
	elif [ -f "$repo/.claude/settings.json" ] && grep -q -F "$dest" "$repo/.claude/settings.json"; then
		# Deleting a hook the settings still run would break it, or trip its fallback. Retired on the apply after the merge.
		echo "kept     $dest (no longer in the kit, but .claude/settings.json still names it: merge the settings, then apply again)"
		files_json=$(jq --arg d "$dest" --arg h "$(stamped "$dest")" '. + {($d): $h}' <<<"$files_json")
	elif [ "$(sha "$repo/$dest")" = "$(stamped "$dest")" ]; then
		rm "$repo/$dest"
		echo "retired  $dest (no longer in the kit)"
	else
		echo "kept     $dest (no longer in the kit, but edited in this repo: delete it if nothing needs it)"
	fi
done < <(retired)
while IFS=$'\t' read -r status mode src dest; do
	have=$repo/$dest
	case $status in
	new | update)
		mkdir -p "$(dirname "$have")"
		cp "$kit/$src" "$have"
		echo "wrote    $dest"
		;;
	edited | removed)
		if confirmed "$dest"; then
			mkdir -p "$(dirname "$have")"
			cp "$kit/$src" "$have"
			echo "replaced $dest (confirmed)"
		else
			echo "kept     $dest ($status in this repo; pass --confirm $dest to replace it)"
		fi
		;;
	current | kept | skipped) ;;
	merge) echo "merge    $dest (by hand from kit/$src, then: kit.sh put)" ;;
	esac
	if [ "$mode" = copy ]; then
		if [ "$status" = skipped ]; then
			hash=
		elif [ -e "$have" ] && { [ "$status" != edited ] || confirmed "$dest"; }; then
			hash=$(sha "$have")
		else
			hash=$(stamped "$dest")
		fi
		[ -n "$hash" ] && files_json=$(jq --arg d "$dest" --arg h "$hash" '. + {($d): $h}' <<<"$files_json")
	fi
done < <(statuses)

new=$(jq -n --arg v "$version" --argjson g "$groups_json" --argjson f "$files_json" --argjson s "$skip_json" --argjson m "$merged_json" \
	'{kit_version: $v, groups: $g, files: $f} + (if $m == {} then {} else {merged: $m} end) + (if $s == [] then {} else {skip: $s} end)')
# Rewrite the stamp only when it changes. It's a guard file, so the sandbox may refuse a write to it.
if [ -f "$stamp" ] && [ "$(jq -S . "$stamp")" = "$(jq -S . <<<"$new")" ]; then
	echo "current  .claude/cyberdeck.json (kit $version)"
else
	printf '%s\n' "$new" > "$stamp"
	echo "stamped  .claude/cyberdeck.json (kit $version)"
fi
