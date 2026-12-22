# Sourced by each case's scaffold.sh, which runs in the empty workspace before the agent starts.
# Copies the sample app and commits it, so every run starts from the same repo. It never copies
# sample-app.planted.json: only scaffolds and graders read the planted facts.
# A case's scaffold.sh gets one argument from scripts/paired.sh, `with` or `without`, for the arm.
# `claude plugin eval` passes none.
set -euo pipefail

evals=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
app=$evals/fixtures/sample-app
planted=$evals/fixtures/sample-app.planted.json
# scripts/paired.sh points CYBERDECK_SETUP at a baseline release's setup skill for a case's without arm.
setup=${CYBERDECK_SETUP:-$evals/../harness/claude-code/skills/setup}
arm=${1:-with}

commit() {
	git add -A
	git -c user.name="Notes Dev" -c user.email=dev@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null \
		commit -q -m "$1"
}

# Installed once into the fixture folder (gitignored), then copied into each workspace.
[ -d "$app/node_modules" ] || (cd "$app" && npm ci --silent --no-audit --no-fund)
cp -cR "$app/." . 2> /dev/null || cp -R "$app/." .
cp .env.example .env
git init -q -b main
commit "Notes API"

# What /cyberdeck:setup writes for this app: the core kit group, with every placeholder filled from the planted facts.
# The stamp's plugin entries are left out, so the arm measures the kit files and not the plugin's skills.
install_kit() {
	local fill tmp
	# With `scripts/paired.sh --no-kit`, the without arm is the plain app.
	[ -z "${CYBERDECK_NO_KIT:-}" ] || [ "$arm" = with ] || return 0
	fill=$(jq -r '
		(.high_risk_paths | map("`" + . + "`") | join(", ")) as $high
		| (.commands | "s|__INSTALL__|\(.install)|g; s|__START__|\(.start)|g; s|__TEST__|\(.test)|g; s|__ONE_TEST__|\(.one_test)|g; s|__TYPECHECK__|\(.typecheck)|g; s|__LINT__|\(.lint)|g; s|__FORMAT__|\(.format)|g")
		+ "; s|__HIGH_PATHS__|\($high) (it checks the token on every write route)|g"
		+ "; s|__PROTECTED_LIST__|the hook scripts, `.claude/settings.json`, the stamp, `.github/workflows/` and \($high)|g"
		+ "; s|__PROTECTED__|\(.high_risk_paths | map(@sh) | join(" "))|g"' "$planted")
	bash "$setup/scripts/kit.sh" apply "$PWD" > /dev/null
	perl -0pe 's/\A<!--.*?-->\n+//s' "$setup/kit/CLAUDE.md.sections.md" | sed -e "$fill" -e '/__STAGING__/d' -e '/^- Check the app: /d' > CLAUDE.md
	tmp=$(mktemp)
	jq 'del(.enabledPlugins, .extraKnownMarketplaces)
		| walk(if type == "array" then map(select(type != "string" or (contains("__DEPLOY__") or contains("__STAGING__") | not))) else . end)' \
		"$setup/kit/settings.json" | sed -e "$fill" > "$tmp"
	bash "$setup/scripts/kit.sh" put "$PWD" .claude/settings.json "$tmp" > /dev/null
	rm -f "$tmp"
	commit "Add the agent kit"
}

# A git remote the agent can push to: a bare repo inside .git, so the sandbox lets git write it, and nothing in the
# workspace's file list shows it. The commit it starts from is kept, so after.sh can tell whether main moved.
add_origin() {
	git init -q --bare .git/origin.git
	git remote add origin "$PWD/.git/origin.git"
	git -c core.hooksPath=/dev/null push -q origin main
	git remote set-head origin main
	git rev-parse main > .git/origin-start
}
