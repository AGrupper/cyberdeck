#!/usr/bin/env bash
# PreToolUse hook for Bash. Refuses the git and GitHub commands only the owner should run:
# - git push with --no-verify, a -c option or a GIT_CONFIG_*/GIT_DIR variable, --force (any kind), --delete, --mirror, --all, --tags, or a refspec starting with + or :
# - any git push from a repo whose pre-push hook isn't the kit's push guard (pre-push.sh), such as another repo's clone
# - git commit --no-verify, gh pr merge, gh api graphql mutations, and gh api writes other than opening or editing a PR
#   or its comments
# The pre-push hook then checks the refs themselves. settings.json runs this with onFailure "block", so if it can't run,
# the command is refused. It stops a slip by a cooperative agent, not a hostile one.
set -euo pipefail

input=$(cat)
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export GUARD_PRE_PUSH=$here/pre-push.sh GUARD_INSTALLER=$here/push-guard.sh
export GUARD_CWD=$(jq -r '.cwd // empty' <<<"$input")
export GUARD_COMMAND=$(jq -r '.tool_input.command // empty' <<<"$input")
[ -n "$GUARD_COMMAND" ] || exit 0

why=$(perl -MText::ParseWords -e '
	use strict; use warnings;
	my ($pre_push, $installer) = @ENV{qw(GUARD_PRE_PUSH GUARD_INSTALLER)};
	my @why;
	sub abs_dir { my ($base, $d) = @_; $d =~ s{^~(?=/|$)}{$ENV{HOME}}; $d = "$base/$d" unless $d =~ m{^/}; return $d }
	sub same_file { my ($a, $b) = @_; open my $x, "<", $a or return 0; open my $y, "<", $b or return 0;
		local $/; return <$x> eq <$y> }
	sub check { my ($cmd, $cwd) = @_;
		for my $seg (split /&&|\|\||[;&|\n]/, $cmd) {
			my @t = grep { defined && length } quotewords(q{\s+}, 0, $seg);
			next unless @t;
			# Strip env assignments and wrapper programs (env, command, time, nice, nohup, exec, xargs, sudo).
			# An assignment that points git at other config or another repo counts as a config override.
			my $envcfg = 0;
			while (@t) {
				if ($t[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)=/) { $envcfg = 1 if $1 =~ /^GIT_(CONFIG|DIR$|WORK_TREE$|EXEC_PATH$)/; shift @t; next }
				(my $w = $t[0]) =~ s{.*/}{};
				last unless $w =~ /^(env|command|builtin|exec|time|nice|nohup|xargs|sudo|stdbuf|timeout)$/;
				shift @t;
				shift @t while @t && $t[0] =~ /^-/ && $t[0] ne "--";
				shift @t if @t && $t[0] eq "--";
				shift @t if $w eq "timeout" && @t && $t[0] =~ /^\d/;
			}
			next unless @t;
			my $prog = $t[0]; $prog =~ s{.*/}{};
			if ($prog eq "cd") { $cwd = abs_dir($cwd, $t[1] // $ENV{HOME}); next }
			if ($prog =~ /^(ba|z|da)?sh$/) {
				for my $i (1 .. $#t) { if ($t[$i] eq "-c" && defined $t[$i + 1]) { check($t[$i + 1], $cwd); last } }
				next;
			}
			if ($prog eq "git") {
				my ($dir, $cfg, $i) = ($cwd, $envcfg, 1);
				while ($i < @t && $t[$i] =~ /^-/) {
					my $o = $t[$i];
					if ($o eq "-C") { $dir = abs_dir($dir, $t[++$i] // ".") }
					elsif ($o =~ /^-c(.*)/ && ($1 || $t[$i + 1] // "") =~ /^alias\./i) { push @why, "git -c alias.* can hide a push. Run the git command itself."; $cfg = 1; $i++ unless $1 }
					elsif ($o eq "-c" || $o =~ /^--config-env/ || $o =~ /^--(git-dir|work-tree)/) { $cfg = 1; $i++ if $o eq "-c" || $o !~ /=/ }
					$i++;
				}
				my $sub = $t[$i] // ""; my @rest = @t[($i + 1) .. $#t];
				# A git alias can hide a push or a --no-verify, so an alias that does either is refused.
				if ($sub =~ /^[\w.-]+$/) {
					my $alias = `git -C \Q$dir\E config --get alias.\Q$sub\E 2>/dev/null`; chomp $alias;
					if ($alias =~ /push|no-verify|^!/) { push @why, "The git alias \"$sub\" runs \"$alias\". Run the git command itself."; next }
				}
				if ($sub eq "commit" && grep { $_ eq "--no-verify" || /^-[a-zA-Z]*n[a-zA-Z]*$/ } @rest) {
					push @why, "git commit --no-verify skips the repo hooks. Commit without it." }
				next unless $sub eq "push";
				push @why, "git push with -c, --git-dir or --work-tree can switch off the push guard. Push with plain git push." if $cfg;
				for (@rest) {
					if ($_ eq "--no-verify") { push @why, "git push --no-verify skips the push guard." }
					elsif (/^--(force|force-with-lease|force-if-includes)(=|$)/ || /^-[a-zA-Z]*f[a-zA-Z]*$/) { push @why, "Force-pushes are off: add a commit on top instead." }
					elsif (/^--(delete|mirror|all|tags|follow-tags|prune)$/ || /^-[a-zA-Z]*d[a-zA-Z]*$/) { push @why, "git push $_ pushes or deletes refs other than your task branch." }
					elsif (/^[+:]/) { push @why, "The refspec $_ force-pushes or deletes." }
				}
				my $hooks = `git -C \Q$dir\E rev-parse --path-format=absolute --git-path hooks 2>/dev/null`; chomp $hooks;
				unless ($hooks ne "" && same_file("$hooks/pre-push", $pre_push)) {
					push @why, "The repo at $dir has no cyberdeck push guard, so a push from it could reach its default branch. "
						. "For a change in another repo: make a task branch there, run \"$installer\" \"$dir\" once, then push "
						. "the task branch and open a PR in that repo. Never push its default branch.";
				}
				next;
			}
			if ($prog eq "gh") {
				my ($sub, $act) = @t[1, 2];
				$sub //= ""; $act //= "";
				if ($sub eq "pr" && $act eq "merge") { push @why, "gh pr merge: only the owner merges."; next }
				next unless $sub eq "api";
				my ($method, $writes, $endpoint, @fields) = ("", 0, "");
				for (my $i = 2; $i < @t; $i++) {
					my $o = $t[$i];
					if ($o =~ /^(-X|--method)(=(.*))?$/) { $method = uc(defined $3 ? $3 : ($t[++$i] // "")) }
					elsif ($o =~ /^(-f|-F|--field|--raw-field)(=(.*))?$/) { $writes = 1; push @fields, defined $3 ? $3 : ($t[++$i] // "") }
					elsif ($o =~ /^--input(=|$)/) { $writes = 1; $i++ unless $o =~ /=/ }
					elsif ($o =~ /^(-H|--header|-q|--jq|-t|--template|--cache|--hostname)$/) { $i++ }
					elsif ($o !~ /^-/ && $endpoint eq "") { $endpoint = $o }
				}
				$method = $writes ? "POST" : "GET" if $method eq "";
				(my $ep = $endpoint) =~ s{^/}{}; $ep =~ s{\?.*}{};
				if ($ep eq "graphql") {
					push @why, "gh api graphql mutations are off. Use gh pr create or gh pr edit." if grep { /mutation/i } @fields, $seg;
					next;
				}
				next if $method eq "GET" || $method eq "HEAD";
				my $repo = qr{repos/[^/]+/[^/]+};
				next if $method eq "POST" && $ep =~ m{^$repo/(pulls|issues/\d+/comments)$};
				next if $method eq "PATCH" && $ep =~ m{^$repo/(pulls/\d+|issues/comments/\d+)$};
				push @why, "gh api $method $endpoint changes GitHub beyond opening or editing a PR and its comments. Ask the owner.";
			}
		}
	}
	check($ENV{GUARD_COMMAND}, $ENV{GUARD_CWD} || ".");
	my %seen; print join(" ", grep { !$seen{$_}++ } @why);
')
[ -n "$why" ] || exit 0
jq -n --arg why "cyberdeck push guard: $why" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
exit 0
