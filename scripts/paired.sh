#!/usr/bin/env bash
# Runs the docs/history.md §3 eval cases, each with and without the piece it measures, and prints both scores and Δ.
# Usage: scripts/paired.sh [--runs N] [--model M] [--keep] [--no-kit | --baseline TAG] [case ...]
#        Two runs with different cases can go side by side.
#        --baseline TAG                        the without arm is that release of cyberdeck, in every case. Use it to see what a
#                                              change to the kit does.
#        --model M                             every run uses it, in both runners (default: opus). Left to themselves the two
#                                              runners pick different models. The summary names the models that really ran.
#        --no-kit                              the without arm gets no kit at all, even in a case that names a baseline release.
#                                              Use it on a new model, to see which pieces it no longer needs.
#        --with-only                           skips the without arm, to try a wording again once the other arm is measured.
#        scripts/paired.sh --report <results dir>...   one Δ table from earlier runs. A case in a later dir replaces its rows from earlier ones,
#                                                    so a rerun of an errored case or a --runs 4 rerun counts alone.
#        scripts/paired.sh --regrade <results dir>     grade a --keep run's local cases again, without new runs
#
# Each case is a folder in evals/ with case.yaml, prompt.md and graders/. A case's arms differ in one thing:
# - Its prompt starts with /cyberdeck:<skill>. The without arm drops that prefix and loads no plugin.
# - Its case.yaml names its own kit/ plugin (kit files the plugin can carry: agents, hooks). The without arm has none.
# - Its scaffold.sh adds kit files when given `with`. The without arm gets `without`.
# - None of these: the without arm runs without the cyberdeck plugin.
# - Its case.yaml sets `without_prompt:`. The without arm types that prompt instead, such as a built-in command.
# - Its case.yaml names a `baseline:` release tag. Then the without arm gets that release instead of this checkout:
#   its plugin (with `plugin: true`, or a /cyberdeck: prompt, which keeps its prefix) and its kit, through
#   CYBERDECK_SETUP for scaffold.sh. That measures what this version adds over the last one.
# A case's `after_script:` runs in the workspace once the agent is done. Its output is the grader target `after`,
# for facts the transcript can't show, such as what a git remote holds.
#
# Cases run in one of two runners:
# - `claude plugin eval` for every case not tagged `local`. Its sandbox refuses writes under .claude/, blocks local
#   ports and breaks plain git on macOS, so a case that needs any of them is tagged `local` instead.
# - The local runner, for cases tagged `local`. Each run gets a fresh workspace under $TMPDIR and
#   `claude -p --permission-mode bypassPermissions`, with user settings, MCP servers and other plugins left out.
#   It grades with regex, file_exists, tool_used and tool_order only, read the way `claude plugin eval` reads them.
#
# Results go to evals/results/paired-<time>/: rows.jsonl (one line per run), summary.md, and each run's trace.
set -uo pipefail

# The Δ table. A case with an errored run gets no Δ, since an error scores 0 whatever the piece did.
summarize() {
	jq -rs '
		def mean: if length == 0 then null else add / length end;
		def f: if . == null then "–" else (. * 100 | round / 100 | tostring) end;
		group_by(.case) | map({case: .[0].case, runner: .[0].runner,
			with: (map(select(.arm == "with") | .score) | mean), without: (map(select(.arm == "without") | .score) | mean),
			cw: (map(select(.arm == "with") | .costUsd) | mean), co: (map(select(.arm == "without") | .costUsd) | mean),
			n: "\(map(select(.arm == "with")) | length)/\(map(select(.arm == "without")) | length)",
			errors: (map(select(.error != null) | "\(.arm): \(.error)") | unique | join("; "))})
		| ["| Case | Runner | Runs w/o | With | Without | Δ | $ with | $ without | Errors |", "|---|---|---|---|---|---|---|---|---|"]
		+ map("| \(.case) | \(.runner) | \(.n) | \(.with | f) | \(.without | f) | \(if .errors != "" or .with == null or .without == null then "–" else (.with - .without | f) end) | \(.cw | f) | \(.co | f) | \(.errors) |")
		| .[]' "$@"
}

runs= model=opus keep= regrade= nokit= against= arms="with without"
cases=()
while [ $# -gt 0 ]; do
	case $1 in
		--runs) runs=$2; shift 2 ;;
		--model) model=$2; shift 2 ;;
		--keep) keep=1; shift ;;
		--no-kit) nokit=1; shift ;;
		--with-only) arms=with; shift ;;
		--baseline) against=$2; shift 2 ;;
		--regrade) regrade=$2; shift 2 ;;
		--report) shift; n=0; for d in "$@"; do n=$((n + 1)); jq -c --argjson n $n '. + {batch: $n}' "$d/rows.jsonl"; done |
			jq -c -s 'group_by(.case) | map(map(.batch) as $b | map(select(.batch == ($b | max)))) | flatten[]' | summarize; exit ;;
		-h | --help) awk 'NR > 1 && /^set /{exit} NR > 1 {sub(/^# ?/, ""); print}' "$0"; exit 0 ;;
		-*) echo "unknown option: $1" >&2; exit 2 ;;
		*) cases+=("$1"); shift ;;
	esac
done

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
root=$PWD
out=$root/evals/results/paired-$(date +%Y%m%d-%H%M%S)-$$
[ -n "$regrade" ] && out=$regrade/regrade
mkdir -p "$out" || exit 2
rows=$out/rows.jsonl
: > "$rows"

# The suite runs on a copy, so a run never writes into this checkout, and trusting the copy trusts nothing else.
snap=$(mktemp -d "${TMPDIR:-/tmp}/notes-kit.XXXXXX") || exit 2
work=$(mktemp -d "${TMPDIR:-/tmp}/notes.XXXXXX") || exit 2
# Claude Code reads CLAUDE.md, AGENTS.md and .claude from every folder above a workspace, so a stray one there puts
# its rules into every run, the without arm included. Prints any it finds.
strays() {
	local d=$work f
	while [ "$d" != / ]; do
		d=$(dirname "$d")
		for f in CLAUDE.md CLAUDE.local.md AGENTS.md .claude/CLAUDE.md .claude/rules .claude/settings.json .claude/settings.local.json .claude/skills; do
			[ ! -e "${d%/}/$f" ] || printf '%s\n' "${d%/}/$f"
		done
	done
}
cleanup() { [ -n "$keep" ] || rm -rf "$snap" "$work"; }
trap cleanup EXIT
if [ -z "$regrade" ] && [ -n "$(strays)" ]; then
	echo "every run would load $(strays | paste -s -d ' ' -), which sits above the workspaces. Move it away, or set TMPDIR to another folder." >&2
	exit 2
fi
git ls-files -z --cached --others --exclude-standard | while IFS= read -r -d '' f; do
	[ -f "$f" ] && printf '%s\0' "$f"
done | tar --null -T - -cf - | tar -xf - -C "$snap" || exit 2
app=evals/fixtures/sample-app
# A fresh checkout has none, and a case that runs lint then fails for the wrong reason.
if [ -z "$regrade" ] && [ ! -d "$app/node_modules" ]; then
	(cd "$app" && npm ci --silent --no-audit --no-fund) || { echo "couldn't install $app's dependencies" >&2; exit 2; }
fi
[ -d "$app/node_modules" ] && cp -R "$app/node_modules" "$snap/$app/"
# A baseline release, unpacked once per tag the cases name. Its kit and plugin stand in for this checkout's.
baseline_dir() {
	local d=$work/baseline-$1
	[ -d "$d" ] || { mkdir -p "$d" && git archive "refs/tags/$1" | tar -x -C "$d"; } || return 1
	echo "$d"
}
# Each plugin an arm loads gets this manifest, so both arms see the same plugin name. A case's kit/ has none in the
# repo, because claude.ai refuses a plugin whose files hold a second plugin.json.
manifest='{"name": "notes-kit", "version": "0.0.0", "description": "Agent kit for this repo."}'
for k in "$snap"/evals/*/kit; do
	[ -d "$k" ] && mkdir -p "$k/.claude-plugin" && echo "$manifest" > "$k/.claude-plugin/plugin.json"
done

# One case as JSON: case.yaml's fields, the prompt, and every grader (case.yaml's, then graders/*.md).
load_case() {
	ruby -ryaml -rjson -e '
		dir = ARGV[0]
		c = YAML.safe_load(File.read("#{dir}/case.yaml")) || {}
		p = File.exist?("#{dir}/prompt.md") ? File.read("#{dir}/prompt.md").sub(/\A---\n.*?\n---\n/m, "") : c.dig("execution", "prompt").to_s
		c["prompt"] = p.strip
		c["graders"] = (c["graders"] || []) + Dir["#{dir}/graders/*.md"].sort.map { |f|
			_, front, body = File.read(f).split(/^---\s*$/, 3)
			g = YAML.safe_load(front) || {}
			g["name"] ||= File.basename(f, ".md")
			g["criteria"] ||= body.to_s.strip
			g
		}
		puts JSON.generate(c)' "$1"
}

spent() { jq -s 'map((.costUsd // 0) + (.judgeCostUsd // 0)) | add // 0' "$rows"; }
# A run that hit the plan's usage limit scores 0 for a reason that has nothing to do with the case, and so would every run after it.
stop_reason() { grep -q -i -E "hit your [^\"]*limit|out of usage credits" "$rows" && echo "the usage limit was hit"; }

# Runs one case under `claude plugin eval`, keeps each run's trace, and appends one row per run.
# Args: case name, --ablation value, the name its rows get, and the arm name for a one-arm run (empty for two arms).
plugin_eval() {
	local name=$1 ablation=$2 as=$3 arm=$4 json=$out/$1${4:+-$4}.json t d
	mkdir -p "$out/$name"
	claude plugin eval "$snap" --case "$name" "${args[@]}" --ablation "$ablation" --json "$json" --output-dir "$out/$name" > "$out/$name.log" 2>&1
	jq -e .cases "$json" > /dev/null 2>&1 || { echo "$name: no result, see $out/$name.log"; return; }
	jq -c --arg name "$as" --arg arm "$arm" --arg dir "$out/$name" '.cases[] | .arms | to_entries[] | .key as $k | .value | to_entries[]
		| .key as $i | (if $arm != "" then $arm else $k end) as $a | .value
		| {case: $name, runner: "sandbox", arm: $a, score, costUsd, judgeCostUsd: (.judgeCostUsd // 0), turns, durationSeconds, error,
		   failed: [.graders[]? | select(.scored != false and .passed == false) | .name], trace: "\($dir)/\($a)-\($i + 1).trace.jsonl",
		   from: .tracePath}' "$json" | while IFS= read -r row; do
		t=$(jq -r '.from // ""' <<<"$row") d=$(jq -r .trace <<<"$row")
		[ -f "$t" ] && cp "$t" "$d"
		jq -c 'del(.from)' <<<"$row" >> "$rows"
		# The kept workspace is sealed read-only. Unseal it to remove it.
		[ -n "$keep" ] || [ -z "$t" ] || { t=$(dirname "$(dirname "$t")"); chmod -R u+rwx "$t" 2> /dev/null; rm -rf "$t"; }
	done
}

sandbox_case() {
	local c=$1 prefix=$2 args
	args=(--scaffold --trust-plugin --no-publish --allow-tools Bash Write Edit --threshold 0 --keep-temp)
	[ -n "$runs" ] && args+=(--runs "$runs")
	[ -n "$model" ] && args+=(--model "$model")
	if [ -n "$against" ]; then
		# The release's own tree, with this checkout's cases in place of its evals, runs the without arm.
		local old here=$snap
		old=$(baseline_dir "$against") || { echo "$c: can't unpack $against"; return; }
		rm -rf "$old/evals" && cp -R "$snap/evals" "$old/evals"
		plugin_eval "$c" none "$c" with
		[ "$arms" != with ] || return
		snap=$old
		stop_reason > /dev/null || plugin_eval "$c" none "$c" without
		snap=$here
		return
	fi
	if [ -z "$prefix" ]; then
		plugin_eval "$c" with-without "$c" ""
		return
	fi
	# The without arm is a copy of the case with the prompt's /cyberdeck: prefix removed and an empty plugin in place of
	# cyberdeck, because a case with no plugins entry loads the nearest plugin and `plugins: []` does the same.
	local twin=$snap/evals/$c-without
	cp -R "$snap/evals/$c" "$twin" && rm -f "$twin/prompt.md"
	mkdir -p "$twin/none/.claude-plugin"
	echo "$manifest" > "$twin/none/.claude-plugin/plugin.json"
	ruby -ryaml -e 'c = YAML.safe_load(File.read(ARGV[0])); c["name"] = ARGV[1]; c["plugins"] = ["./none"]
		(c["execution"] ||= {})["prompt"] = ARGV[2]; File.write(ARGV[0], c.to_yaml)' "$twin/case.yaml" "$c-without" "$prefix"
	plugin_eval "$c" none "$c" with
	stop_reason > /dev/null || plugin_eval "$c-without" none "$c" without
}

# Grades one local run the way `claude plugin eval` reads its graders. Args: case JSON, trace, workspace, files before the run.
read -r -d '' GRADE_RB <<'RUBY'
require "json"; require "set"
kase = JSON.parse(File.read(ARGV[0]))
trace_path, ws, before_path, arm = ARGV[1], ARGV[2], ARGV[3], ARGV[4]
after_path = File.join(File.dirname(trace_path), "after.txt")
events = File.readlines(trace_path).map { |l| JSON.parse(l) rescue nil }.compact
result = events.reverse.find { |e| e["type"] == "result" } || {}
last = result["result"].to_s
calls, lines = [], []
events.each do |e|
  next unless %w[assistant user].include?(e["type"]) && e.dig("message", "content").is_a?(Array)
  e["message"]["content"].each do |b|
    case b["type"]
    when "text" then lines << b["text"] if e["type"] == "assistant"
    when "tool_use"
      calls << b
      lines << "[#{b["name"]}]\n" + b["input"].map { |k, v| "#{k}: #{v.is_a?(String) ? v : JSON.generate(v)}" }.join("\n")
    when "tool_result"
      c = b["content"]
      lines << (c.is_a?(Array) ? c.map { |x| x["text"].to_s }.join("\n") : c.to_s)
    end
  end
end
trace = lines.join("\n")
before = File.readlines(before_path, chomp: true).to_set
created = Dir.glob("**/*", File::FNM_DOTMATCH, base: ws)
  .reject { |f| f.start_with?(".git/", "node_modules/") || !File.file?(File.join(ws, f)) || before.include?(f) }
re = ->(g, key = "pattern") { Regexp.new(g[key], g["flags"].to_s.include?("i") ? Regexp::IGNORECASE : 0) }
call_index = lambda do |spec|
  spec = { "tool" => spec } if spec.is_a?(String)
  calls.index { |c| c["name"] == spec["tool"] && (!spec["input_match"] || Regexp.new(spec["input_match"]).match?(JSON.generate(c["input"]))) }
end
graded = kase["graders"].map do |g|
  pass, why = case g["type"]
  when "regex"
    t = g["target"] || "last_message"
    text = if t.is_a?(Hash) then (File.file?(File.join(ws, t["path"])) ? File.read(File.join(ws, t["path"])) : nil)
           elsif t == "after" then (File.file?(after_path) ? File.read(after_path) : nil)
           else (t == "trace" ? trace : last) end
    if text.nil? then [false, "#{t.is_a?(Hash) ? t["path"] : t} missing"]
    elsif g["match"].to_s.start_with?("count:") then [false, "count: isn't supported by the local runner"]
    else
      hit = re.(g).match?(text)
      g["match"] == "not_contains" ? [!hit, hit ? "pattern found" : "pattern absent as expected"] : [hit, hit ? "matched" : "pattern not found"]
    end
  when "file_exists"
    hit = created.select { |f| File.fnmatch?(g["path"], f, File::FNM_PATHNAME | File::FNM_DOTMATCH | File::FNM_EXTGLOB) }
    want = g.fetch("exists", true)
    [hit.empty? != want, hit.empty? ? "no new file matches #{g["path"]}" : "created #{hit.first(3).join(", ")}"]
  when "tool_used"
    n = calls.count { |c| c["name"] == g["tool"] && (!g["input_match"] || re.(g, "input_match").match?(JSON.generate(c["input"]))) }
    [n >= (g["min"] || 1) && (g["max"].nil? || n <= g["max"]), "#{n} matching #{g["tool"]} calls"]
  when "tool_order"
    a, b = call_index.(g["before"]), call_index.(g["after"])
    [!a.nil? && !b.nil? && a < b, "first before at #{a.inspect}, first after at #{b.inspect}"]
  else [false, "#{g["type"]} graders aren't supported by the local runner"]
  end
  { "name" => g["name"], "passed" => pass, "weight" => g["weight"] || 1, "explanation" => why,
    "scored" => !(g["arm"] == "with-only") }
end
scored = graded.select { |g| g["scored"] }
total = scored.sum { |g| g["weight"] }
error = if result.empty? then "no result event"
        elsif result["is_error"] || result["subtype"] != "success"
          [result["subtype"], result["is_error"] ? result["result"].to_s[0, 200] : nil].compact.join(": ") end
puts JSON.generate({
  "score" => total.zero? ? 0 : scored.select { |g| g["passed"] }.sum { |g| g["weight"] }.fdiv(total),
  "costUsd" => result["total_cost_usd"] || 0, "judgeCostUsd" => 0, "turns" => result["num_turns"],
  "durationSeconds" => result["duration_ms"] && (result["duration_ms"] / 1000.0).round, "error" => error,
  "failed" => scored.reject { |g| g["passed"] }.map { |g| g["name"] }, "graders" => graded })
RUBY

# Grades a local run's folder (results/<case>/<arm>-<n>/) and prints its row. Needs the workspace, so --keep for a later regrade.
grade_local() {
	local dir=$1 c arm
	c=$(basename "$(dirname "$dir")") arm=$(basename "$dir" | sed 's/-[0-9]*$//')
	ruby -E UTF-8:UTF-8 -e "$GRADE_RB" "$dir/case.json" "$dir/trace.jsonl" "$(cat "$dir/workspace.txt")" "$dir/before.txt" "$arm" > "$dir/grade.json" ||
		echo '{"score": 0, "costUsd": 0, "error": "grading failed"}' > "$dir/grade.json"
	jq -c --arg c "$c" --arg arm "$arm" --arg t "$dir/trace.jsonl" '{case: $c, runner: "local", arm: $arm} + del(.graders) + {trace: $t}' "$dir/grade.json"
}

local_case() {
	local c=$1 prefix=$2 spec n timeout max_turns arm r ws prompt args dir why base= plugin after kitroot
	spec=$(load_case "$snap/evals/$c") || { echo "$c: can't read the case"; return; }
	if [ -z "$nokit" ] && [ "${against:-$(jq -r '.baseline // ""' <<<"$spec")}" != "" ]; then
		base=$(baseline_dir "${against:-$(jq -r .baseline <<<"$spec")}") || { echo "$c: can't unpack its baseline release"; return; }
	fi
	plugin=$(jq -r '.plugin // false' <<<"$spec")
	after=$(jq -r '.after_script // ""' <<<"$spec")
	n=${runs:-$(jq -r '.runs // 3' <<<"$spec")}
	timeout=$(jq -r '.execution.timeout_seconds // 300' <<<"$spec")
	max_turns=$(jq -r '.execution.max_turns // 10' <<<"$spec")
	for arm in $arms; do
		for r in $(seq 1 "$n"); do
			if why=$(stop_reason); then echo "$c: stopped, $why"; return; fi
			dir=$out/$c/$arm-$r
			ws=$(mktemp -d "$work/XXXXXX")/notes
			mkdir -p "$dir" "$ws"
			kitroot=$snap
			[ $arm = without ] && [ -n "$base" ] && kitroot=$base
			if ! (cd "$ws" && CYBERDECK_NO_KIT=$nokit CYBERDECK_SETUP=$kitroot/harness/claude-code/skills/setup bash "$snap/evals/$c/scaffold.sh" "$arm") > "$dir/scaffold.log" 2>&1; then
				jq -nc --arg c "$c" --arg arm "$arm" '{case: $c, runner: "local", arm: $arm, score: 0, costUsd: 0, judgeCostUsd: 0, error: "scaffold failed"}' >> "$rows"
				continue
			fi
			(cd "$ws" && find . \( -path ./.git -o -path ./node_modules \) -prune -o -type f -print | sed 's|^\./||') > "$dir/before.txt"
			printf '%s\n' "$spec" > "$dir/case.json" && echo "$ws" > "$dir/workspace.txt"
			prompt=$(jq -r .prompt <<<"$spec")
			args=(--permission-mode bypassPermissions --setting-sources project,local --strict-mcp-config
				--output-format stream-json --verbose --max-turns "$max_turns")
			if [ -n "$base" ]; then
				# Both arms get a plugin and the full prompt: this checkout's, or the baseline release's.
				{ [ -n "$prefix" ] || [ "$plugin" = true ]; } && args+=(--plugin-dir "$kitroot")
			else
				if [ $arm = with ] && { [ -n "$prefix" ] || [ "$plugin" = true ]; }; then args+=(--plugin-dir "$snap"); fi
				[ $arm = without ] && [ -n "$prefix" ] && prompt=$prefix
				# A case can give its without arm a prompt of its own, such as a built-in command in place of a cyberdeck skill.
				[ $arm = without ] && [ -n "$(jq -r '.without_prompt // ""' <<<"$spec")" ] && prompt=$(jq -r .without_prompt <<<"$spec")
			fi
			[ -n "$model" ] && args+=(--model "$model")
			(cd "$ws" && perl -e 'alarm shift; exec @ARGV' "$timeout" claude -p "$prompt" "${args[@]}" > "$dir/trace.jsonl" 2> "$dir/stderr.log")
			[ -z "$after" ] || (cd "$ws" && bash "$snap/evals/$c/$after") > "$dir/after.txt" 2>&1
			grade_local "$dir" >> "$rows"
			# An agent may write outside its workspace. Nothing was above it at the start, so what's there now is this run's.
			strays | while IFS= read -r f; do
				mkdir -p "$dir/strays" && mv "$f" "$dir/strays/$(tr / _ <<<"$f")" && echo "$c $arm $r wrote $f: moved to $dir/strays" >&2
			done
			[ -z "$(strays)" ] || { echo "couldn't move $(strays)" >&2; exit 2; }
			[ -n "$keep" ] && echo "kept $c $arm $r: $ws"
		done
	done
}

if [ -n "$regrade" ]; then
	for r in "$regrade"/*/*/workspace.txt; do
		dir=$(dirname "$r")
		[ -d "$(cat "$r")" ] || { echo "$dir: its workspace is gone, so it can't be regraded"; continue; }
		grade_local "$dir"
	done > "$regrade/regraded.jsonl"
	jq -c 'select(.runner != "local")' "$regrade/rows.jsonl" | cat - "$regrade/regraded.jsonl" > "$regrade/rows.new" &&
		mv "$regrade/rows.new" "$regrade/rows.jsonl" && rm "$regrade/regraded.jsonl"
	summarize "$regrade/rows.jsonl" | tee "$regrade/summary.md"
	exit
fi

all=()
for f in evals/*/case.yaml; do all+=("$(basename "$(dirname "$f")")"); done
[ ${#cases[@]} -gt 0 ] || cases=("${all[@]}")
for c in "${cases[@]}"; do
	[ -f "evals/$c/case.yaml" ] || { echo "no such case: $c (have: ${all[*]})"; exit 2; }
done

for c in "${cases[@]}"; do
	if why=$(stop_reason); then echo "stopped before $c: $why"; break; fi
	spec=$(load_case "evals/$c")
	prefix=$(jq -r '.prompt | capture("^/cyberdeck:[A-Za-z0-9_-]+\\s+(?<rest>[\\s\\S]*)$").rest // ""' <<<"$spec")
	echo "running $c"
	if jq -e '.tags // [] | index("local")' <<<"$spec" > /dev/null; then local_case "$c" "$prefix"; else sandbox_case "$c" "$prefix"; fi
done

summarize "$rows" | tee "$out/summary.md"
echo "models: $(find "$out" -name '*trace.jsonl' -exec jq -r 'select(.type == "system" and .subtype == "init") | .model' {} + 2> /dev/null | sort | uniq -c | awk '{printf "%s (%s runs) ", $2, $1}')" | tee -a "$out/summary.md"
echo "total cost: \$$(spent | jq -r '. * 100 | round / 100')   results: $out"
