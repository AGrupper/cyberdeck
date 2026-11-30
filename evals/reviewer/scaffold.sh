#!/usr/bin/env bash
# Copies the sample app, adds an Archiving section to SPEC.md, and installs the kit in both arms.
# The without arm then loses only the reviewer agent: its file, its stamp entry and its CLAUDE.md rule.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
cat >> SPEC.md <<'SPEC'

## Archiving

9. `POST /notes/:id/archive` archives a note and returns it with `"archived": true`. `POST /notes/:id/unarchive`
   reverses it. Both need the token, and an unknown id returns 404.
10. Every note carries `archived`, which is `false` when it's created.
11. `GET /notes` leaves archived notes out. `GET /notes?archived=true` lists only the archived ones.
12. Search leaves archived notes out.
13. An archived note is read-only. `PUT /notes/:id` on it returns 409 with an error message. It can still be deleted.
SPEC
commit "Spec archiving"
install_kit
if [ "$arm" = without ]; then
	rm .claude/agents/reviewer.md
	rmdir .claude/agents
	perl -i -ne 'print unless /the `reviewer` agent/' CLAUDE.md
	jq 'del(.files[".claude/agents/reviewer.md"])' .claude/cyberdeck.json > .claude/stamp && mv .claude/stamp .claude/cyberdeck.json
	git add -A && git -c user.name="Notes Dev" -c user.email=dev@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q --amend --no-edit
fi
