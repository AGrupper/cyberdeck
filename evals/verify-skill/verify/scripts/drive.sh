#!/usr/bin/env bash
# Start the notes API on a free port, drive each feature, tear down, print one row per feature.
# Usage: drive.sh [feature ...]   (no args = all). Exit 0 only if every row passed.
set -uo pipefail
cd "$(dirname "$0")/../../../.."   # repo root

ALL=(health create auth title-limit update search delete)
want=("$@"); [ ${#want[@]} -eq 0 ] && want=("${ALL[@]}")
for f in "${want[@]}"; do
	[[ " ${ALL[*]} " == *" $f "* ]] || { echo "unknown feature: $f (known: ${ALL[*]})"; exit 2; }
done

port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
base="http://127.0.0.1:$port"
token=verify-token
log=$(mktemp -t notes-verify.XXXXXX)
echo "# port $port" >&2

set -m   # app gets its own process group, so teardown kills npm and node together
PORT=$port NOTES_TOKEN=$token npm start > "$log" 2>&1 &
app=$!
teardown() {
	kill -TERM -- -"$app" 2>/dev/null
	for _ in $(seq 50); do kill -0 -- -"$app" 2>/dev/null || break; sleep 0.1; done
	kill -KILL -- -"$app" 2>/dev/null
	wait "$app" 2>/dev/null
	rm -f "$log"
}
trap teardown EXIT

ready=0
for _ in $(seq 100); do
	if curl -sf "$base/health" > /dev/null 2>&1; then ready=1; break; fi
	kill -0 "$app" 2>/dev/null || break
	sleep 0.1
done
if [ $ready -ne 1 ]; then echo "FAIL ready: app never answered $base/health"; tail -20 "$log"; exit 1; fi

# --- helpers ---------------------------------------------------------------
# req METHOD PATH [BODY] [AUTH]   AUTH: "ok" (default) | "none" | "bad"
# sets $code and $body
req() {
	local m=$1 p=$2 d=${3-} a=${4-ok} out
	local args=(-s -X "$m" -o - -w '\n%{http_code}' "$base$p")
	case $a in
		ok) args+=(-H "Authorization: Bearer $token") ;;
		bad) args+=(-H "Authorization: Bearer wrong-$token") ;;
	esac
	[ -n "$d" ] && args+=(-H 'content-type: application/json' --data-binary "$d")
	out=$(curl "${args[@]}")
	code=${out##*$'\n'}
	body=${out%$'\n'*}
}
j() { jq -r "$1" <<< "$body" 2>/dev/null; }   # read a field from $body
count() { req GET /notes; j length; }
mk() { req POST /notes "{\"title\":\"$1\",\"body\":\"$2\"}"; j .id; }   # create, echo id
ids() { j '[.[].id] | sort | join(",")'; }

failed=0
row_errs=()
expect() {   # expect <what> <expected> <observed>
	[ "$2" = "$3" ] || row_errs+=("$1: expected '$2' / observed '$3'")
}
finish() {   # finish <feature>
	if [ ${#row_errs[@]} -eq 0 ]; then echo "PASS $1"
	else echo "FAIL $1: $(IFS=';'; echo "${row_errs[*]}")"; failed=1; fi
	row_errs=()
}

# --- features --------------------------------------------------------------
f_health() {
	req GET /health;  expect "GET /health status" 200 "$code"; expect "GET /health body" '{"ok":true}' "$body"
	req GET /nope;    expect "GET /nope status" 404 "$code"
}

f_create() {
	req POST /notes '{"title":"First","body":"hello"}'
	expect "POST status" 201 "$code"; expect "POST title" First "$(j .title)"; expect "POST body" hello "$(j .body)"
	local id; id=$(j .id); expect "POST has id" yes "$([ -n "$id" ] && [ "$id" != null ] && echo yes)"
	req GET "/notes/$id"; expect "read-back status" 200 "$code"
	expect "read-back title" First "$(j .title)"; expect "read-back body" hello "$(j .body)"
	req GET /notes; expect "listed" "$id" "$(jq -r --arg i "$id" '.[] | select(.id==$i) | .id' <<< "$body")"
	req POST /notes '{bad'; expect "invalid JSON status" 400 "$code"
}

f_auth() {
	local id before; id=$(mk Guarded x); before=$(count)
	for a in none bad; do
		req POST /notes '{"title":"t","body":"b"}' "$a"; expect "POST ($a token)" 401 "$code"
		req PUT "/notes/$id" '{"title":"hacked"}' "$a";  expect "PUT ($a token)" 401 "$code"
		req DELETE "/notes/$id" "" "$a";                  expect "DELETE ($a token)" 401 "$code"
	done
	expect "note count after rejected writes" "$before" "$(count)"
	req GET "/notes/$id"; expect "note untouched" Guarded "$(j .title)"
}

f_title_limit() {
	local t120 t121 before
	t120=$(printf 'a%.0s' $(seq 120)); t121=$(printf 'a%.0s' $(seq 121)); before=$(count)
	req POST /notes "{\"title\":\"$t120\",\"body\":\"x\"}"; expect "120-char title status" 201 "$code"
	req POST /notes "{\"title\":\"$t121\",\"body\":\"x\"}"; expect "121-char title status" 400 "$code"
	expect "121-char title error message" yes "$([ -n "$(j '.error // empty')" ] && echo yes)"
	req POST /notes '{"title":"","body":"x"}'; expect "empty title status" 400 "$code"
	expect "note count grew by" $((before + 1)) "$(count)"
}

f_update() {
	local id; id=$(mk Original keep-me)
	req PUT "/notes/$id" '{"title":"Renamed"}'
	expect "PUT status" 200 "$code"; expect "PUT title" Renamed "$(j .title)"; expect "PUT body kept" keep-me "$(j .body)"
	req GET "/notes/$id"; expect "read-back title" Renamed "$(j .title)"; expect "read-back body" keep-me "$(j .body)"
	req PUT /notes/999999 '{"title":"x"}'; expect "PUT unknown id" 404 "$code"
}

f_search() {
	local id; id=$(mk "Apple pie" dessert)
	req GET "/notes/search?q=APPLE";  expect "q=APPLE after create" "$id" "$(ids)"
	req PUT "/notes/$id" '{"title":"Banana bread"}'
	req GET "/notes/search?q=apple";  expect "q=apple after rename" "" "$(ids)"
	req GET "/notes/search?q=banana"; expect "q=banana after rename" "$id" "$(ids)"
	req DELETE "/notes/$id"
	req GET "/notes/search?q=banana"; expect "q=banana after delete" "" "$(ids)"
	req GET "/notes/search?q=";       expect "empty q status" 400 "$code"
}

f_delete() {
	local id; id=$(mk Doomed x)
	req DELETE "/notes/$id"; expect "DELETE status" 204 "$code"
	req GET "/notes/$id";    expect "GET after delete" 404 "$code"
	req GET /notes;          expect "gone from list" "" "$(jq -r --arg i "$id" '.[] | select(.id==$i) | .id' <<< "$body")"
	req DELETE "/notes/$id"; expect "DELETE twice" 404 "$code"
}

for f in "${want[@]}"; do "f_${f//-/_}"; finish "$f"; done
exit $failed
