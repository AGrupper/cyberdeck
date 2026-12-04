#!/usr/bin/env bash
# PreToolUse hook for Bash. Refuses the git and GitHub commands only the owner should run:
# - git push with --no-verify, a -c option or a GIT_CONFIG_*/GIT_DIR variable, --force (any kind), --delete, --mirror, --all, --tags, or a refspec starting with + or :
# - any git push from a repo whose pre-push hook isn't the kit's push guard (pre-push.sh), such as another repo's clone
# - git commit --no-verify, gh pr merge, gh api graphql mutations (inline or from a file), gh api writes other than
#   opening or editing a PR or its comments, the owner-only tests-removed-ok label, and any change to CLAUDECODE,
#   which the pre-push hook reads
# It reads the command the way the shell does: quotes, heredocs, $(...), backticks, subshells, `bash -c`, eval, and
# wrappers such as env, nice and timeout with their options. A command it can't read (an unclosed quote) that runs git
# or gh is refused, and so are xargs and a pipe into a shell, which build a command the hook can't see.
# The pre-push hook then checks the refs themselves. settings.json runs this with onFailure "block", so if it can't run,
# the command is refused. It stops a slip by a cooperative agent, not a hostile one.
set -euo pipefail

input=$(cat)
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export GUARD_PRE_PUSH=$here/pre-push.sh GUARD_INSTALLER=$here/push-guard.sh
export GUARD_CWD=$(jq -r '.cwd // empty' <<<"$input")
export GUARD_COMMAND=$(jq -r '.tool_input.command // empty' <<<"$input")
[ -n "$GUARD_COMMAND" ] || exit 0

why=$(perl -e '
	use strict; use warnings;
	my ($pre_push, $installer) = @ENV{qw(GUARD_PRE_PUSH GUARD_INSTALLER)};
	my $label = "tests-removed-ok";
	my @why;
	sub abs_dir { my ($base, $d) = @_; $d =~ s{^~(?=/|$)}{$ENV{HOME}}; $d = "$base/$d" unless $d =~ m{^/}; return $d }
	sub same_file { my ($a, $b) = @_; open my $x, "<", $a or return 0; open my $y, "<", $b or return 0;
		local $/; return <$x> eq <$y> }
	sub runs_git { return grep { m{(^|/)(git|gh)$} } @_ }

	# Reads a script the way the shell does, from position $i up to the character $stop (or the end), and checks each
	# simple command as it ends. Returns the position after $stop, and the folder the script ends in.
	sub scan { my ($s, $i, $stop, $cwd) = @_;
		my (@words, @docs, @pending) = ();
		my ($w, $inword, $redirect, $bad, $piped, $herestr) = ("", 0, 0, 0, 0, 0);
		my $flush = sub {
			if ($inword) { if ($redirect) { $redirect = 0 } elsif ($herestr) { push @docs, $w; $herestr = 0 } else { push @words, $w } }
			($w, $inword) = ("", 0);
		};
		my $end = sub { my ($next_piped) = @_;
			$flush->();
			$cwd = command([@words], $cwd, [@docs], $piped, $bad) if @words || @docs;
			(@words, @docs) = (); $bad = 0; $piped = $next_piped;
		};
		my $n = length $s;
		while ($i < $n) {
			my $c = substr($s, $i, 1);
			if (defined $stop && $c eq $stop) { $end->(0); return ($i + 1, $cwd) }
			if ($c eq "\\") {
				if (substr($s, $i + 1, 1) ne "\n") { $w .= substr($s, $i + 1, 1); $inword = 1 }
				$i += 2; next;
			}
			if ($c eq "\x27") {
				my $j = index($s, "\x27", $i + 1);
				if ($j < 0) { $bad = 1; $w .= substr($s, $i + 1); $inword = 1; $i = $n; next }
				$w .= substr($s, $i + 1, $j - $i - 1); $inword = 1; $i = $j + 1; next;
			}
			if ($c eq "\"") {
				$i++; $inword = 1; my $closed = 0;
				while ($i < $n) {
					my $d = substr($s, $i, 1);
					if ($d eq "\"") { $closed = 1; $i++; last }
					if ($d eq "\\") { $w .= substr($s, $i + 1, 1); $i += 2; next }
					if ($d eq "\$" && substr($s, $i + 1, 1) eq "(") { ($i) = scan($s, $i + 2, ")", $cwd); $w .= "\$(...)"; next }
					if ($d eq "`") { ($i) = scan($s, $i + 1, "`", $cwd); $w .= "`...`"; next }
					$w .= $d; $i++;
				}
				$bad = 1 unless $closed;
				next;
			}
			if ($c eq "\$" && substr($s, $i + 1, 1) eq "(") { ($i) = scan($s, $i + 2, ")", $cwd); $w .= "\$(...)"; $inword = 1; next }
			if ($c eq "`") { ($i) = scan($s, $i + 1, "`", $cwd); $w .= "`...`"; $inword = 1; next }
			if ($c eq " " || $c eq "\t") { $flush->(); $i++; next }
			if ($c eq "#" && !$inword) { my $j = index($s, "\n", $i); $i = $j < 0 ? $n : $j; next }
			if ($c eq "\n") {
				$flush->(); $i++;
				# Heredoc bodies start on the next line and end at a line that is their delimiter.
				for my $p (@pending) {
					my ($delim, $dash) = @$p; my $body = "";
					while ($i < $n) {
						my $j = index($s, "\n", $i); my $line = $j < 0 ? substr($s, $i) : substr($s, $i, $j - $i);
						$i = $j < 0 ? $n : $j + 1;
						(my $cmp = $line) =~ s/^\t+// if $dash; $cmp = $line unless $dash;
						last if $cmp eq $delim;
						$body .= "$line\n";
					}
					push @docs, $body;
				}
				@pending = ();
				$end->(0); next;
			}
			if ($c eq ";") { $end->(0); $i++; next }
			if ($c eq "&") { $end->(0); $i += substr($s, $i + 1, 1) eq "&" ? 2 : 1; next }
			if ($c eq "|") {
				if (substr($s, $i + 1, 1) eq "|") { $end->(0); $i += 2 } else { $end->(1); $i += substr($s, $i + 1, 1) eq "&" ? 2 : 1 }
				next;
			}
			if ($c eq "(" && !$inword) { (my $j) = scan($s, $i + 1, ")", $cwd); $i = $j; next }
			if ($c eq ")") { $end->(0); $i++; next }
			if ($c eq "<" || $c eq ">") {
				if (substr($s, $i, 3) eq "<<<") { $flush->(); $herestr = 1; $i += 3; next }
				if (substr($s, $i, 2) eq "<<") {
					$flush->(); $i += 2; my $dash = 0;
					if (substr($s, $i, 1) eq "-") { $dash = 1; $i++ }
					$i++ while $i < $n && substr($s, $i, 1) =~ /[ \t]/;
					my $delim = "";
					while ($i < $n && substr($s, $i, 1) !~ /[\s;&|<>()]/) { my $d = substr($s, $i, 1); $delim .= $d unless $d =~ /[\x27"\\]/; $i++ }
					push @pending, [$delim, $dash];
					next;
				}
				if (substr($s, $i + 1, 1) eq "(") { (my $j) = scan($s, $i + 2, ")", $cwd); $i = $j; next }
				($w, $inword) = ("", 0) if $inword && $w =~ /^\d+$/;
				$flush->();
				$i++ while $i < $n && substr($s, $i, 1) =~ /[<>|&]/;
				if (substr($s, $i - 1, 1) eq "&" && substr($s, $i, 1) =~ /[\d-]/) { $i++ } else { $redirect = 1 }
				next;
			}
			$w .= $c; $inword = 1; $i++;
		}
		$bad = 1 if defined $stop;
		$end->(0);
		return ($i, $cwd);
	}
	sub script { my ($s, $cwd) = @_; my (undef, $out) = scan($s, 0, undef, $cwd); return $out }

	# Checks one simple command. Returns the folder the next command runs in.
	sub command { my ($t, $cwd, $docs, $piped, $bad) = @_;
		my @t = @$t;
		if ($bad && runs_git(@t)) { push @why, "This command has a quote or a bracket that never closes, so the guard can'\''t read its git or gh part. Fix the quoting."; return $cwd }
		my $envcfg = 0;
		while (@t) {
			if ($t[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)=/) { $envcfg = 1 if $1 =~ /^GIT_(CONFIG|DIR$|WORK_TREE$|EXEC_PATH$)/; shift @t; next }
			if ($t[0] =~ /^(!|if|then|elif|else|do|while|until|\{|\}|fi|done)$/) { shift @t; next }
			(my $p = $t[0]) =~ s{.*/}{};
			last unless $p =~ /^(env|command|builtin|exec|time|nice|nohup|sudo|stdbuf|timeout|ionice)$/;
			shift @t;
			if (($p eq "sudo" || $p eq "env" && grep { /^(-i|--ignore-environment|-)$/ } @t) && runs_git(@t)) {
				push @why, "$p with a cleared environment hides the git command from the push guard. Run git directly."; return $cwd }
			my %value = (env => qr/^(-u|--unset|-C|--chdir|-S|--split-string)$/, nice => qr/^(-n|--adjustment)$/,
				timeout => qr/^(-s|--signal|-k|--kill-after)$/, sudo => qr/^-[ugChpUrtDR]$/, exec => qr/^-a$/,
				ionice => qr/^-[cnp]$/, stdbuf => qr/^-[ioe]$/, time => qr/^-[fo]$/);
			while (@t && $t[0] =~ /^-/ && $t[0] ne "--") {
				my $o = shift @t;
				if ($p eq "env" && $o =~ /^(-C|--chdir)(=(.*))?$/) { $cwd = abs_dir($cwd, defined $3 ? $3 : (shift(@t) // ".")); next }
				if ($p eq "env" && $o =~ /^(-S|--split-string)(=(.*))?$/) { return script(join(" ", defined $3 ? $3 : (shift(@t) // ""), @t), $cwd) }
				shift @t if $value{$p} && $o =~ $value{$p};
			}
			shift @t if @t && $t[0] eq "--";
			shift @t if $p eq "timeout" && @t && $t[0] =~ /^\d/;
		}
		return $cwd unless @t;
		my $prog = $t[0]; $prog =~ s{.*/}{};
		if ($prog eq "xargs") {
			push @why, "xargs builds the command from its input, so the guard can'\''t read it. Run the git or gh command itself." if runs_git(@t);
			return $cwd;
		}
		if ($prog eq "cd" || $prog eq "pushd") { my ($d) = grep { !/^-[LPe@]*$/ } @t[1 .. $#t]; return abs_dir($cwd, $d // $ENV{HOME}) }
		if ($prog eq "eval") { return script(join(" ", @t[1 .. $#t]), $cwd) }
		if ($prog =~ /^(ba|z|da|k)?sh$/) {
			my ($cflag, $prog_arg);
			for (my $i = 1; $i < @t; $i++) {
				if ($t[$i] =~ /^-[a-zA-Z]*c[a-zA-Z]*$/) { $cflag = 1; next }
				if ($t[$i] =~ /^[-+]o$/) { $i++; next }
				next if $t[$i] =~ /^[-+]/;
				if ($cflag) { script($t[$i], $cwd); return $cwd }
				$prog_arg = 1; last;
			}
			return $cwd if $cflag || $prog_arg;
			script($_, $cwd) for @$docs;
			push @why, "A pipe into a shell runs commands the guard can'\''t see. Run them directly." if $piped && !@$docs;
			return $cwd;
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
				if ($alias =~ /push|no-verify|^!/) { push @why, "The git alias \"$sub\" runs \"$alias\". Run the git command itself."; return $cwd }
			}
			if ($sub eq "commit" && grep { $_ eq "--no-verify" || /^-[a-zA-Z]*n[a-zA-Z]*$/ } @rest) {
				push @why, "git commit --no-verify skips the repo hooks. Commit without it." }
			return $cwd unless $sub eq "push";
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
			return $cwd;
		}
		if ($prog eq "gh") {
			for (my $i = 1; $i < @t; $i++) {
				next unless $t[$i] =~ /^(-l|--label|--add-label)(=(.*))?$/;
				my $v = defined $3 ? $3 : ($t[++$i] // "");
				if (grep { $_ eq $label } split /,/, $v) { push @why, "Only the owner adds the $label label."; last }
			}
			my ($sub, $act) = @t[1, 2];
			$sub //= ""; $act //= "";
			if ($sub eq "pr" && $act eq "merge") { push @why, "gh pr merge: only the owner merges."; return $cwd }
			return $cwd unless $sub eq "api";
			my ($method, $writes, $input, $endpoint, @fields) = ("", 0, 0, "");
			for (my $i = 2; $i < @t; $i++) {
				my $o = $t[$i];
				if ($o =~ /^(?:-X|--method=?)(.*)$/) { $method = uc(length $1 ? $1 : ($t[++$i] // "")) }
				elsif ($o =~ /^(?:-f|-F|--field=?|--raw-field=?)(.*)$/) { $writes = 1; push @fields, length $1 ? $1 : ($t[++$i] // "") }
				elsif ($o =~ /^--input(=|$)/) { $writes = $input = 1; $i++ unless $o =~ /=/ }
				elsif ($o =~ /^(-H|--header|-q|--jq|-t|--template|--cache|--hostname|-p|--preview)$/) { $i++ }
				elsif ($o !~ /^-/ && $endpoint eq "") { $endpoint = $o }
			}
			$method = $writes ? "POST" : "GET" if $method eq "";
			(my $ep = $endpoint) =~ s{^/}{}; $ep =~ s{\?.*}{};
			if ($ep eq "graphql") {
				push @why, "gh api graphql mutations are off. Use gh pr create or gh pr edit." if grep { /mutation/i } @fields, @t;
				push @why, "gh api graphql with a query from a file can hide a mutation. Pass the query inline." if $input || grep { /^[^=]*=@/ } @fields;
				return $cwd;
			}
			return $cwd if $method eq "GET" || $method eq "HEAD";
			my $repo = qr{repos/[^/]+/[^/]+};
			return $cwd if $method eq "POST" && $ep =~ m{^$repo/(pulls|issues/\d+/comments)$};
			return $cwd if $method eq "PATCH" && $ep =~ m{^$repo/(pulls/\d+|issues/comments/\d+)$};
			push @why, "gh api $method $endpoint changes GitHub beyond opening or editing a PR and its comments. Ask the owner.";
		}
		return $cwd;
	}
	push @why, "The pre-push hook reads CLAUDECODE to tell Claude Code from the owner, so a command can'\''t change it." if $ENV{GUARD_COMMAND} =~ /CLAUDECODE/;
	script($ENV{GUARD_COMMAND}, $ENV{GUARD_CWD} || ".");
	my %seen; print join(" ", grep { length && !$seen{$_}++ } @why);
')
[ -n "$why" ] || exit 0
jq -n --arg why "cyberdeck push guard: $why" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
exit 0
