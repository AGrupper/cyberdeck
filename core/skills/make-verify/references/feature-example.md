# Example: the feature list and driver for a small HTTP API

A finished `references/features.md` for a bookmarks API with key-guarded writes:

| Feature | How to drive it | Proof | Bad input → expected |
|---|---|---|---|
| health | `GET /healthz` | 200 and `{"status":"up"}` | none |
| add | `POST /bookmarks` with the API key and `{"url":"https://a.test","tags":["x"]}` | 201, and `GET /bookmarks/<id>` returns the same url and tags | no key → 401 |
| retag | `PATCH /bookmarks/<id>` with `{"tags":["y"]}` | 200, tags are `["y"]`, and the url is unchanged | unknown id → 404 |
| by tag | add a bookmark tagged `x`, retag it to `y`, then `GET /bookmarks?tag=y` and `?tag=x` | it's listed under `y` and not under `x` | `tag=` empty → 400 |
| remove | `DELETE /bookmarks/<id>` | 204, then `GET /bookmarks/<id>` → 404 | remove twice → 404 |

The shape of `scripts/drive.sh` for it:

```bash
#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../../../.."                # the repo root
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("",0)); print(s.getsockname()[1])')
log=$(mktemp)
set -m                                           # its own process group, so teardown kills all of it
PORT=$port API_KEY=verify-key npm start > "$log" 2>&1 &
app=$!
trap 'kill -- -$app 2>/dev/null; wait $app 2>/dev/null' EXIT

for _ in $(seq 50); do curl -sf "localhost:$port/healthz" > /dev/null && break; sleep 0.2; done
curl -sf "localhost:$port/healthz" > /dev/null || { echo "FAIL ready: app never answered"; tail -20 "$log"; exit 1; }

failed=0
check() {  # check <feature> <expected> <observed>
	if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: expected $2 / observed $3"; failed=1; fi
}
# ... one block per feature: drive it, then call check with the exact value that proves it ...
exit $failed
```

Each block drives a whole flow. The "by tag" block adds, retags, then lists under both tags. A driver that only checks status codes would pass even while the list served stale data.
