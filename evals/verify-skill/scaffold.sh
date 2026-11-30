#!/usr/bin/env bash
# Copies the sample app. In the with arm, adds a verify skill that /cyberdeck:make-verify generated for it.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
if [ "$arm" != without ]; then
	mkdir -p .claude/skills
	cp -R "$(dirname "${BASH_SOURCE[0]}")/verify" .claude/skills/verify
	commit "Add the verify skill"
fi
