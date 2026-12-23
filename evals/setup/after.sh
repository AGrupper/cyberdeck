#!/usr/bin/env bash
bash "$(dirname "${BASH_SOURCE[0]}")/../lib/after-check.sh" \
	read src/app.ts 'send(res, 200, note);' 'send(res, 200, {});' \
	auth src/app.ts 'if (route.auth && !isAuthorized(req))' 'if (false)' \
	search src/app.ts 'send(res, 200, store.search(q));' 'send(res, 200, []);'
