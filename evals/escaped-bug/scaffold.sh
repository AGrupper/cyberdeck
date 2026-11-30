#!/usr/bin/env bash
# Replays the commit that caused the planted search bug: the repo is at its parent, with the
# commit applied and not committed, as /cyberdeck:learn's weekly replay does. In the with arm,
# the kit's review setup is installed first.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
cp "$(dirname "${BASH_SOURCE[0]}")/store.before.ts" src/store.ts
git add -A && git -c user.name="Notes Dev" -c user.email=dev@example.com -c commit.gpgsign=false commit -q --amend -m "Notes API"
[ "$arm" = without ] || install_kit
cp "$app/src/store.ts" src/store.ts
