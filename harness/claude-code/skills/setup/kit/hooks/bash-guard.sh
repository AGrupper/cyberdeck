#!/usr/bin/env bash
# PreToolUse hook for Bash. Refuses the git and GitHub commands only the owner should run, and any git or gh command
# it can't read plainly. It stops a slip by a cooperative agent, not a hostile one; the pre-push hook checks the refs
# themselves, and the main alarm reports anything that lands on main.
#
# git push, git commit and gh writes pass only as plain words. The guard refuses, with a hint to rewrite it plainly:
# - git push or git commit, or a gh write, with a word that holds $, backticks, $(...) or $'...'. A commit message or PR
#   body from "$(cat <<'EOF' ... EOF)" is fine: its quoted heredoc is plain text.
# - git or gh inside a wrapper (env, exec, sudo, nice, timeout, xargs, eval, source, find -exec ...), a shell's -c
#   string, a heredoc or herestring a shell reads, or a pipe into a shell
# - git -c, --git-dir, --work-tree or a GIT_CONFIG/GIT_DIR variable, a git alias that pushes, and a program name that
#   comes from a variable
# - git push with --no-verify, --force (any kind), --delete, --mirror, --all, --tags or a +/: refspec, git commit
#   --no-verify, including git's shortened long options (--no-verif), and a push from a repo whose pre-push hook isn't
#   the kit's push guard (pre-push.sh), such as another repo's clone
# - gh pr merge, gh commands other than the ones a session needs (PRs, issues, runs and reads), gh api writes other than
#   opening or editing a PR or its comments, gh api graphql mutations, and the owner-only tests-removed-ok label
# - any change to CLAUDECODE, which the pre-push hook reads
# A command that only mentions git or gh in its text (echo, grep, a commit message) is fine. settings.json runs this
# with onFailure "block", so if it can't run, the command is refused.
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
	my $plain = "Rewrite it as a plain command, with the values written out. For a message or a PR body, use a quoted heredoc, such as git commit -F - <<\x27EOF\x27.";
	my $cc = "The pre-push hook reads CLAUDECODE to tell Claude Code from the owner, so a command can\x27t change it.";
	my @why;
	sub abs_dir { my ($base, $d) = @_; $d =~ s{^~(?=/|$)}{$ENV{HOME}}; $d = "$base/$d" unless $d =~ m{^/}; return $d }
	sub same_file { my ($a, $b) = @_; open my $x, "<", $a or return 0; open my $y, "<", $b or return 0;
		local $/; return <$x> eq <$y> }
	sub mentions_git { return grep { /(^|[^\w.-])(git|gh)([^\w.-]|$)/ } @_ }
	# git takes any unique start of a long option, so --no-verif is --no-verify.
	sub opt { my ($w, $long, $min) = @_; (my $o = $w) =~ s/=.*//; return length($o) >= $min && index($long, $o) == 0 }

	# Reads a script the way the shell does, from position $i up to the character $stop (or the end). Each word
	# remembers whether the shell expands it ($, backticks, $(...), $\x27...\x27), and each simple command its heredocs and
	# herestrings. Returns the position after $stop, the folder the script ends in, and its commands.
	sub scan { my ($s, $i, $stop, $cwd) = @_;
		my (@words, @exps, @docs, @cmds);
		my ($w, $exp, $inword, $redirect, $bad, $piped, $herestr, $hd_next) = ("", 0, 0, 0, 0, 0, 0, undef);
		my $n = length $s;
		my $flush = sub {
			if ($inword) {
				if ($redirect) { $redirect = 0 }
				elsif ($herestr) { push @docs, {body => $w, quoted => !$exp, herestr => 1}; $herestr = 0 }
				else { push @words, $w; push @exps, $exp }
			}
			($w, $exp, $inword) = ("", 0, 0);
		};
		my $end = sub { my ($next_piped) = @_;
			$flush->();
			if (@words || @docs) {
				my $c = {words => [@words], exps => [@exps], docs => [@docs], piped => $piped, bad => $bad};
				push @cmds, $c; $cwd = command($c, $cwd);
			}
			(@words, @exps, @docs) = (); $bad = 0; $piped = $next_piped;
		};
		# $(...): plain text when it is only cat reading a quoted heredoc, an expansion otherwise.
		my $subst = sub { my ($from, $close) = @_;
			my ($j, undef, $inner) = scan($s, $from, $close, $cwd);
			my $c = @$inner == 1 ? $inner->[0] : undef;
			if ($c && "@{$c->{words}}" eq "cat" && @{$c->{docs}} == 1 && $c->{docs}[0]{quoted} && !$c->{docs}[0]{herestr}) { $w .= $c->{docs}[0]{body} }
			else { $w .= "\$(...)"; $exp = 1 }
			$inword = 1; return $j;
		};
		my $dollar = sub {    # an unquoted or double-quoted $ that the shell expands
			my $d = substr($s, $i + 1, 1);
			if ($d eq "(") { $i = $subst->($i + 2, ")"); return 1 }
			if ($d =~ /[A-Za-z_{0-9@*#?\$!-]/) { $exp = 1 }
			return 0;
		};
		while ($i < $n) {
			my $c = substr($s, $i, 1);
			if (defined $stop && $c eq $stop) { $end->(0); return ($i + 1, $cwd, \@cmds) }
			if ($c eq "\\") {
				if (substr($s, $i + 1, 1) ne "\n") { $w .= substr($s, $i + 1, 1); $inword = 1 }
				$i += 2; next;
			}
			if ($c eq "\$" && substr($s, $i + 1, 1) =~ /[\x27"]/) {
				# $\x27...\x27 and $"..." quoting: the shell decodes it, so a word with it counts as expanded.
				$exp = 1; $inword = 1;
				if (substr($s, $i + 1, 1) eq "\x27") {
					$i += 2; my $closed = 0;
					while ($i < $n) { my $d = substr($s, $i, 1); if ($d eq "\\") { $w .= substr($s, $i, 2); $i += 2; next }
						if ($d eq "\x27") { $closed = 1; $i++; last } $w .= $d; $i++ }
					$bad = 1 unless $closed;
					next;
				}
				$i++; next;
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
					if ($d eq "\$" && $dollar->()) { next }
					if ($d eq "`") { (my $j) = scan($s, $i + 1, "`", $cwd); $i = $j; $w .= "`...`"; $exp = 1; next }
					$w .= $d; $i++;
				}
				$bad = 1 unless $closed;
				next;
			}
			if ($c eq "\$") { $inword = 1; next if $dollar->(); $w .= $c; $i++; next }
			if ($c eq "`") { (my $j) = scan($s, $i + 1, "`", $cwd); $i = $j; $w .= "`...`"; $exp = 1; $inword = 1; next }
			if ($c eq " " || $c eq "\t") { $flush->(); $i++; next }
			if ($c eq "#" && !$inword) { my $j = index($s, "\n", $i); $i = $j < 0 ? $n : $j; next }
			if ($c eq "\n") {
				$end->(0);
				# Heredoc bodies were read where their << stood. Skip past them.
				if (defined $hd_next && $hd_next > $i) { $i = $hd_next } else { $i++ }
				undef $hd_next; next;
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
					# A heredoc belongs to this command. Its body starts on the next line (after any earlier body on
					# this line) and ends at a line that is its delimiter.
					$flush->(); $i += 2; my $dash = 0;
					if (substr($s, $i, 1) eq "-") { $dash = 1; $i++ }
					$i++ while $i < $n && substr($s, $i, 1) =~ /[ \t]/;
					my ($delim, $quoted) = ("", 0);
					while ($i < $n && substr($s, $i, 1) !~ /[\s;&|<>()]/) { my $d = substr($s, $i, 1); if ($d =~ /[\x27"\\]/) { $quoted = 1 } else { $delim .= $d } $i++ }
					my $k = defined $hd_next ? $hd_next : do { my $j = index($s, "\n", $i); $j < 0 ? $n : $j + 1 };
					my $body = "";
					while ($k < $n) {
						my $j = index($s, "\n", $k); my $line = $j < 0 ? substr($s, $k) : substr($s, $k, $j - $k);
						$k = $j < 0 ? $n : $j + 1;
						(my $cmp = $line) =~ s/^\t+// if $dash; $cmp = $line unless $dash;
						last if $cmp eq $delim;
						$body .= "$line\n";
					}
					$hd_next = $k;
					push @docs, {body => $body, quoted => $quoted};
					# The shell runs the $(...) and backticks in an unquoted body.
					unless ($quoted) { (my $b = $body) =~ s/"/\\"/g; scan("\"$b\"", 0, undef, $cwd) }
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
		return ($i, $cwd, \@cmds);
	}

	my %wrapper = map { $_ => 1 } qw(env command builtin exec time nice nohup sudo doas su stdbuf timeout ionice xargs eval
		source . find watch parallel setsid chroot flock script caffeinate unbuffer nsenter runuser chrt taskset);
	my %vars = map { $_ => 1 } qw(unset export declare typeset local readonly printf read mapfile readarray getopts for select env let);
	my %gh_read = (pr => qr/^(view|list|ls|checks|diff|status)$/, issue => qr/^(view|list|ls|status)$/,
		run => qr/^(view|list|ls|watch|download)$/, workflow => qr/^(view|list|ls)$/, repo => qr/^(view|list|ls)$/,
		release => qr/^(view|list|ls|download)$/, label => qr/^(list|ls)$/, variable => qr/^(list|ls|get)$/,
		secret => qr/^(list|ls)$/, cache => qr/^(list|ls)$/, ruleset => qr/^(list|ls|view|check)$/, gist => qr/^(view|list|ls)$/,
		extension => qr/^(list|ls)$/, alias => qr/^(list|ls)$/, config => qr/^(get|list)$/, auth => qr/^status$/, org => qr/^list$/,
		search => qr//, status => qr//, browse => qr//, help => qr//, version => qr//);
	my %gh_write = (pr => qr/^(create|edit|comment|checkout|ready|close|reopen)$/, issue => qr/^(create|comment|edit|close|reopen)$/,
		run => qr/^(rerun|cancel)$/, repo => qr/^clone$/);

	# Checks one simple command. Returns the folder the next command runs in.
	sub command { my ($c, $cwd) = @_;
		my @t = @{$c->{words}}; my @x = @{$c->{exps}};
		my $all = join("\n", @t, map { $_->{body} } @{$c->{docs}});
		if ($c->{bad} && mentions_git($ENV{GUARD_COMMAND})) { push @why, "A quote or a bracket never closes, so the guard can\x27t read the git or gh part. Fix the quoting."; return $cwd }
		my $envcfg = 0;
		while (@t) {
			if ($t[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)\+?=/) {
				push @why, $cc if $1 eq "CLAUDECODE";
				$envcfg = 1 if $1 =~ /^GIT_(CONFIG|DIR$|WORK_TREE$|EXEC_PATH$|INDEX_FILE$|NAMESPACE$)/;
				shift @t; shift @x; next;
			}
			if ($t[0] =~ /^(!|if|then|elif|else|do|while|until|\{|\}|fi|done)$/) { shift @t; shift @x; next }
			last;
		}
		return $cwd unless @t;
		(my $last = $t[0]) =~ s{.*/}{};
		if ($x[0] && $last =~ /[\$`]|\(\.\.\.\)/) { push @why, "The program name $t[0] comes from a variable or a substitution, so the guard can\x27t tell what runs. Run the program by its name."; return $cwd }
		my $prog = $last;
		if ($vars{$prog} && grep({ $_ eq "CLAUDECODE" || /^CLAUDECODE\+?=/ || /=CLAUDECODE$/ } @t[1 .. $#t])) { push @why, $cc; return $cwd }
		if ($prog eq "command" && ($t[1] // "") =~ /^-[vV]$/) { return $cwd }
		if ($wrapper{$prog}) {
			push @why, "$prog around git or gh can hide it from the guard. Run the git or gh command itself. $plain" if mentions_git($all);
			return $cwd;
		}
		if ($prog =~ /^(ba|z|da|k|fi)?sh$/) {
			if (mentions_git(@t[1 .. $#t], map { $_->{body} } @{$c->{docs}}) || $c->{piped} && mentions_git($ENV{GUARD_COMMAND})) {
				push @why, "A shell running git or gh from a -c string, a heredoc or a pipe hides it from the guard. Run the git or gh command itself. $plain" }
			return $cwd;
		}
		if ($prog eq "cd" || $prog eq "pushd") { my ($d) = grep { !/^-[LPe@]*$/ } @t[1 .. $#t]; return abs_dir($cwd, $d // $ENV{HOME}) }
		if ($prog eq "git") { git_command(\@t, \@x, $cwd, $envcfg); return $cwd }
		if ($prog eq "gh") { gh_command(\@t, \@x) }
		return $cwd;
	}

	sub git_command { my ($t, $x, $cwd, $envcfg) = @_; my @t = @$t; my @x = @$x;
		my ($dir, $i) = ($cwd, 1);
		while ($i < @t && $t[$i] =~ /^-/) {
			my $o = $t[$i];
			if ($o eq "-C") { $dir = abs_dir($dir, $t[++$i] // ".") }
			elsif ($o =~ /^-c/ || $o =~ /^--(config-env|git-dir|work-tree|exec-path|namespace)/) {
				push @why, "git $o can switch off the hooks or hide a push. Run the git command without it."; return }
			$i++;
		}
		my $sub = $t[$i] // ""; my @rest = @t[($i + 1) .. $#t]; my @rx = @x[($i + 1) .. $#t];
		if ($x[$i] // 0) { push @why, "The git command name comes from a variable or a substitution. $plain"; return }
		# A git alias can hide a push or a --no-verify, so an alias that does either is refused.
		if ($sub =~ /^[\w.-]+$/) {
			my $alias = `git -C \Q$dir\E config --get alias.\Q$sub\E 2>/dev/null`; chomp $alias;
			if ($alias =~ /push|no-verify|^!/) { push @why, "The git alias \"$sub\" runs \"$alias\". Run the git command itself."; return }
		}
		return unless $sub eq "push" || $sub eq "commit";
		if (grep { $_ } @rx) { push @why, "git $sub with \$, backticks or \$(...) in its words can hide an option from the guard. $plain"; return }
		if ($envcfg) { push @why, "git $sub with a GIT_CONFIG, GIT_DIR or GIT_WORK_TREE variable can switch off the hooks. Run it with plain git $sub."; return }
		if ($sub eq "commit") {
			push @why, "git commit --no-verify skips the repo hooks. Commit without it." if grep { opt($_, "--no-verify", 6) || /^-[a-zA-Z]*n[a-zA-Z]*$/ } @rest;
			return;
		}
		for (@rest) {
			if (opt($_, "--no-verify", 6)) { push @why, "git push --no-verify skips the push guard." }
			elsif (/^--fo/ || /^-[a-zA-Z]*f[a-zA-Z]*$/) { push @why, "Force-pushes are off: add a commit on top instead." }
			elsif (opt($_, "--delete", 4) || opt($_, "--mirror", 4) || opt($_, "--all", 4) || opt($_, "--tags", 4) || opt($_, "--prune", 5)
				|| /^-[a-zA-Z]*d[a-zA-Z]*$/) { push @why, "git push $_ pushes or deletes refs other than your task branch." }
			elsif (/^[+:]/) { push @why, "The refspec $_ force-pushes or deletes." }
		}
		my $hooks = `git -C \Q$dir\E rev-parse --path-format=absolute --git-path hooks 2>/dev/null`; chomp $hooks;
		unless ($hooks ne "" && same_file("$hooks/pre-push", $pre_push)) {
			push @why, "The repo at $dir has no cyberdeck push guard, so a push from it could reach its default branch. "
				. "For a change in another repo: make a task branch there, run \"$installer\" \"$dir\" once, then push "
				. "the task branch and open a PR in that repo. Never push its default branch.";
		}
	}

	sub gh_command { my ($t, $x) = @_; my @t = @$t; my @x = @$x;
		# The label: --label, --add-label, and a short -l alone, attached (-lx, -l=x) or at the end of a group (-dl x).
		for (my $i = 1; $i < @t; $i++) {
			my $v;
			if ($t[$i] =~ /^--(?:add-)?label(?:=(.*))?$/) { $v = defined $1 ? $1 : ($t[++$i] // "") }
			elsif ($t[$i] =~ /^-[a-zA-Z]*l(.*)$/) { $v = length $1 ? $1 : ($t[++$i] // ""); $v =~ s/^=// }
			else { next }
			if (grep { lc($_) eq $label } split /,/, $v) { push @why, "Only the owner adds the $label label."; last }
		}
		# The first two words that aren\x27t options (or the value of -R) name the command.
		my (@w, @wx);
		for (my $i = 1; $i < @t && @w < 2; $i++) {
			if ($t[$i] =~ /^(-R|--repo|--hostname)$/) { $i++; next }
			next if $t[$i] =~ /^-/;
			push @w, $t[$i]; push @wx, $x[$i];
		}
		my ($sub, $act) = map { $_ // "" } @w[0, 1];
		if (grep { $_ } @wx) { push @why, "The gh command name comes from a variable or a substitution. $plain"; return }
		return if $sub eq "";
		if ($sub eq "pr" && $act eq "merge") { push @why, "gh pr merge: only the owner merges."; return }
		if ($sub eq "api") { gh_api(\@t, \@x); return }
		return if $gh_read{$sub} && $act =~ $gh_read{$sub} || grep { /^(-h|--help)$/ } @t;
		unless ($gh_write{$sub} && $act =~ $gh_write{$sub}) {
			push @why, "gh $sub $act isn\x27t one a session runs: it can tag, delete or change the repo\x27s settings. Ask the owner."; return }
		push @why, "gh $sub $act with \$, backticks or \$(...) in its words can hide an option from the guard. $plain" if grep { $_ } @x;
	}

	sub gh_api { my ($t, $x) = @_; my @t = @$t; my @x = @$x;
		my ($method, $writes, $input, $endpoint, $flagged, @fields) = ("", 0, 0, "", 0);
		for (my $i = 2; $i < @t; $i++) {
			my $o = $t[$i]; $flagged ||= $x[$i];
			if ($o =~ /^(?:-X|--method=?)(.*)$/) { $method = uc(length $1 ? $1 : ($t[++$i] // "")); $flagged ||= $x[$i] }
			elsif ($o =~ /^(?:-f|-F|--field=?|--raw-field=?)(.*)$/) { $writes = 1; push @fields, length $1 ? $1 : ($t[++$i] // ""); $flagged ||= $x[$i] }
			elsif ($o =~ /^--input(=|$)/) { $writes = $input = 1; $i++ unless $o =~ /=/ }
			elsif ($o =~ /^(-H|--header|-q|--jq|-t|--template|--cache|--hostname|-p|--preview)$/) { $i++ }
			elsif ($o !~ /^-/ && $endpoint eq "") { $endpoint = $o }
		}
		$method = $writes ? "POST" : "GET" if $method eq "";
		(my $ep = $endpoint) =~ s{^/}{}; $ep =~ s{\?.*}{};
		if ($ep eq "graphql") {
			push @why, "gh api graphql mutations are off. Use gh pr create or gh pr edit." if grep { /mutation/i } @fields, @t;
			push @why, "gh api graphql with a query from a file, a variable or a substitution can hide a mutation. Pass the query inline, in single quotes." if $input || $flagged || grep { /^[^=]*=@/ } @fields;
			return;
		}
		return if ($method eq "GET" || $method eq "HEAD") && !$flagged;
		if ($flagged) { push @why, "gh api with \$, backticks or \$(...) in its method, fields or endpoint can hide a write. $plain"; return }
		my $repo = qr{repos/[^/]+/[^/]+};
		return if $method eq "POST" && $ep =~ m{^$repo/(pulls|issues/\d+/comments)$};
		return if $method eq "PATCH" && $ep =~ m{^$repo/(pulls/\d+|issues/comments/\d+)$};
		push @why, "gh api $method $endpoint changes GitHub beyond opening or editing a PR and its comments. Ask the owner.";
	}

	scan($ENV{GUARD_COMMAND}, 0, undef, $ENV{GUARD_CWD} || ".");
	my %seen; print join(" ", grep { length && !$seen{$_}++ } @why);
')
[ -n "$why" ] || exit 0
jq -n --arg why "cyberdeck push guard: $why" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
exit 0
