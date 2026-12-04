#!/usr/bin/env bash
# PreToolUse hook for Bash. Refuses the git and GitHub commands only the owner should run, and any Bash call around
# git or gh that it can't read plainly. It stops a slip by a cooperative agent, not a hostile one: the pre-push hook
# checks the refs themselves, and the main alarm reports anything that lands on main.
#
# A Bash call that mentions git or gh anywhere (after quotes, \-escapes and $'...' are undone) is strict:
# - Every command in it is git, gh, cd, a command that only prints or reads (echo, grep, cat, jq, read ...), or a build
#   or test runner (npm, make, node ...) whose words don't mention git or gh. Anything else (a shell, eval, source, env,
#   timeout, xargs running more than a reader, export, unset, trap, a function ...) is refused: run it in its own call.
# - git push, git commit and gh writes take only plain words: no $, backticks, $(...), $'...', globs or {a,b}. A message
#   or PR body from "$(cat <<'EOF' ... EOF)" is plain text.
# In any call:
# - A program name built by the shell ($X, =git, g{i,}t, $'...') is refused, and so is code built at run time: a shell,
#   eval or wrapper with an expanded word or <(...), xargs or find -exec running a shell, and a pipe into a shell
#   (except from cat with a quoted heredoc, which the guard reads).
# - git -c, --git-dir, a GIT_CONFIG or GIT_DIR variable or an unknown global option with push or commit, a git alias
#   that pushes, git push with --no-verify, --force (any kind), --delete, --mirror, --all, --tags or a +/: refspec, git
#   commit --no-verify (git's shortened options too, like --no-verif), and a push from a repo whose pre-push hook isn't
#   the kit's push guard (pre-push.sh), such as another repo's clone
# - gh pr merge, gh commands other than the ones a session needs (PRs, issues, runs and reads), gh options before the
#   command name other than -R, gh api writes other than opening or editing a PR or its comments, gh api graphql
#   mutations, and the owner-only tests-removed-ok label
# - any change to CLAUDECODE, which the pre-push hook reads
# settings.json runs this with onFailure "block", so if it can't run, the command is refused.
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
	my $own = "In a Bash call that runs git or gh, use only git, gh, cd and simple commands (echo, grep, cat, jq, npm, make). Run anything else in its own call.";
	my $cc = "The pre-push hook reads CLAUDECODE to tell Claude Code from the owner, so a command can\x27t change it.";
	my @why;
	our ($collect, $strict, @seen) = (1, 0);
	sub refuse { push @why, @_ unless $collect }
	sub abs_dir { my ($base, $d) = @_; $d =~ s{^~(?=/|$)}{$ENV{HOME}}; $d = "$base/$d" unless $d =~ m{^/}; return $d }
	sub same_file { my ($a, $b) = @_; open my $x, "<", $a or return 0; open my $y, "<", $b or return 0;
		local $/; return <$x> eq <$y> }
	sub mentions_git { return grep { /(^|[^\w.-])(git|gh)(-[\w-]+)?([^\w.-]|$)/ } @_ }
	sub base { (my $p = shift // "") =~ s{.*/}{}; return $p }
	# git takes any unique start of a long option, so --no-verif is --no-verify.
	sub opt { my ($w, $long, $min) = @_; (my $o = $w) =~ s/=.*//; return length($o) >= $min && index($long, $o) == 0 }
	# $\x27...\x27 quoting, decoded the way the shell does.
	sub ansi { my $s = shift; my %e = (n => "\n", t => "\t", r => "\r", e => "\e", a => "\a", b => "\b", f => "\f", v => "\x0b");
		$s =~ s{\\(?:x([0-9a-fA-F]{1,2})|([0-7]{1,3})|u([0-9a-fA-F]{1,4})|(.))}{defined $1 ? chr(hex $1) : defined $2 ? chr(oct $2) : defined $3 ? chr(hex $3) : ($e{$4} // $4)}ges;
		return $s }

	my %shell = map { $_ => 1 } qw(sh bash zsh dash ksh mksh yash ash fish csh tcsh busybox);
	# Programs that run their arguments, or other code, in some way.
	my %exec = (%shell, map { $_ => 1 } qw(eval source . exec builtin command env nohup nice timeout gtimeout time sudo doas su
		parallel watch xcrun arch noglob nocorrect script trap alias function coproc setsid chroot flock caffeinate unbuffer
		nsenter runuser chrt taskset stdbuf ionice));
	my %vars = map { $_ => 1 } qw(unset export declare typeset local readonly printf read mapfile readarray getopts for select env let set);
	# Allowed next to git or gh: commands that only print, read or test, and runners whose words don\x27t mention git.
	my %text = map { $_ => 1 } qw(echo printf cat head tail wc sort uniq cut tr grep egrep fgrep rg ag ls pwd true false test [ [[ :
		jq diff date sleep basename dirname realpath which type tee mkdir touch file stat column nl read mapfile readarray
		for case wait exit return popd);
	my %run = map { $_ => 1 } qw(npm pnpm yarn npx bun deno node python python3 pytest uv cargo go make tsc vitest jest rm cp mv ln
		chmod sed awk proof.sh push-guard.sh kit.sh prettier biome eslint curl);

	# Reads a script the way the shell does, from position $i up to the character $stop (or the end). Each word
	# remembers whether the shell expands it ($, backticks, $(...), $\x27...\x27, globs, {a,b}), and each simple command its
	# heredocs, its herestrings and the command piped into it. Returns the position after $stop, the folder the script
	# ends in, and its commands.
	sub scan { my ($s, $i, $stop, $cwd) = @_;
		my (@words, @exps, @docs, @cmds);
		my ($w, $exp, $uq, $inword, $redirect, $bad, $piped, $prev, $herestr, $hd_next) = ("", 0, "", 0, 0, 0, 0, undef, 0, undef);
		my $n = length $s;
		my $flush = sub {
			if ($inword) {
				$exp = 1 if $uq =~ /[*?\[]/ || $uq =~ /\{[^{}]*(,|\.\.)[^{}]*\}/ || $uq =~ /^=/;
				if ($redirect) { $redirect = 0 }
				elsif ($herestr) { push @docs, {body => $w, quoted => !$exp, herestr => 1}; push @seen, $w; $herestr = 0 }
				else { push @words, $w; push @exps, $exp; push @seen, $w }
			}
			($w, $exp, $uq, $inword) = ("", 0, "", 0);
		};
		my $end = sub { my ($next_piped) = @_;
			$flush->();
			my $c;
			if (@words || @docs) {
				$c = {words => [@words], exps => [@exps], docs => [@docs], piped => $piped, prev => ($piped ? $prev : undef), bad => $bad};
				push @cmds, $c; $cwd = command($c, $cwd);
			}
			(@words, @exps, @docs) = (); $bad = 0; $piped = $next_piped; $prev = $c;
		};
		# $(...) inside double quotes that is only cat reading a quoted heredoc is plain text, as the shell gives it
		# (trailing newlines dropped). Anything else is an expansion.
		my $subst = sub { my ($from, $close, $dq) = @_;
			my ($j, undef, $inner) = scan($s, $from, $close, $cwd);
			my $c = @$inner == 1 ? $inner->[0] : undef;
			if ($dq && $c && "@{$c->{words}}" eq "cat" && @{$c->{docs}} == 1 && $c->{docs}[0]{quoted} && !$c->{docs}[0]{herestr}) {
				(my $b = $c->{docs}[0]{body}) =~ s/\n+\z//; $w .= $b }
			else { $w .= "\$(...)"; $exp = 1 }
			$inword = 1; return $j;
		};
		my $dollar = sub { my ($dq) = @_;    # an unquoted or double-quoted $ that the shell expands
			my $d = substr($s, $i + 1, 1);
			if ($d eq "(") { $i = $subst->($i + 2, ")", $dq); return 1 }
			$exp = 1 if $d =~ /[A-Za-z_{0-9@*#?\$!=~^-]/;
			return 0;
		};
		while ($i < $n) {
			my $c = substr($s, $i, 1);
			if (defined $stop && $c eq $stop) { $end->(0); return ($i + 1, $cwd, \@cmds) }
			if ($c eq "\\") {
				if (substr($s, $i + 1, 1) ne "\n") { $w .= substr($s, $i + 1, 1); $inword = 1 }
				$i += 2; next;
			}
			if ($c eq "\$" && substr($s, $i + 1, 1) eq "\x27") {
				$i += 2; $exp = 1; $inword = 1; my ($closed, $raw) = (0, "");
				while ($i < $n) { my $d = substr($s, $i, 1); if ($d eq "\\") { $raw .= substr($s, $i, 2); $i += 2; next }
					if ($d eq "\x27") { $closed = 1; $i++; last } $raw .= $d; $i++ }
				$w .= ansi($raw); $bad = 1 unless $closed;
				next;
			}
			if ($c eq "\$" && substr($s, $i + 1, 1) eq "\"") { $exp = 1; $i++; next }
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
					if ($d eq "\\") {
						my $e = substr($s, $i + 1, 1);
						if ($e eq "\n") { $i += 2 } elsif ($e =~ /[\$`"\\]/) { $w .= $e; $i += 2 } else { $w .= "\\"; $i++ }
						next;
					}
					if ($d eq "\$" && $dollar->(1)) { next }
					if ($d eq "`") { (my $j) = scan($s, $i + 1, "`", $cwd); $i = $j; $w .= "`...`"; $exp = 1; next }
					$w .= $d; $i++;
				}
				$bad = 1 unless $closed;
				next;
			}
			if ($c eq "\$") { $inword = 1; next if $dollar->(0); $w .= $c; $uq .= $c; $i++; next }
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
					push @docs, {body => $body, quoted => $quoted}; push @seen, $body;
					# The shell runs the $(...) and backticks in an unquoted body.
					unless ($quoted) { (my $b = $body) =~ s/"/\\"/g; scan("\"$b\"", 0, undef, $cwd) }
					next;
				}
				if (substr($s, $i + 1, 1) eq "(") {
					# <(...) and >(...): a file name made at run time.
					(my $j) = scan($s, $i + 2, ")", $cwd); $flush->(); ($w, $exp, $inword) = ("<(...)", 1, 1); $i = $j; next }
				($w, $inword) = ("", 0) if $inword && $w =~ /^\d+$/;
				$flush->();
				$i++ while $i < $n && substr($s, $i, 1) =~ /[<>|&]/;
				if (substr($s, $i - 1, 1) eq "&" && substr($s, $i, 1) =~ /[\d-]/) { $i++ } else { $redirect = 1 }
				next;
			}
			$w .= $c; $uq .= $c; $inword = 1; $i++;
		}
		$bad = 1 if defined $stop;
		$end->(0);
		return ($i, $cwd, \@cmds);
	}

	# A program name the shell doesn\x27t change: plain characters, or a $VAR/ prefix before a plain path.
	sub plain_prog { my ($w, $e) = @_;
		return 1 if $w =~ /^(\[\[?|:)$/;
		return $w =~ m{^(~/)?[A-Za-z0-9_./+:@%-]+$} unless $e;
		return $w =~ m{^\$\{?[A-Za-z_][A-Za-z0-9_]*\}?/[A-Za-z0-9_./+:@%-]+$} && base($w) !~ /^(git|gh)(-|$)/;
	}
	sub plain_cat { my ($c) = @_; return $c && "@{$c->{words}}" eq "cat" && @{$c->{docs}} == 1 && $c->{docs}[0]{quoted} }

	# Checks one simple command. Returns the folder the next command runs in.
	sub command { my ($c, $cwd) = @_;
		my @t = @{$c->{words}}; my @x = @{$c->{exps}};
		if ($c->{bad} && $strict) { refuse "A quote or a bracket never closes, so the guard can\x27t read the git or gh part. Fix the quoting."; return $cwd }
		my $envcfg = 0;
		while (@t) {
			if ($t[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)(\[[^\]]*\])?\+?=(.*)$/s) {
				my ($name, $value) = ($1, $3);
				refuse $cc if $name =~ /^CLAUDE/ || $strict && $value =~ /CLAUDE/;
				$envcfg = 1 if $name =~ /^GIT_/ && $name !~ /^GIT_(PAGER|EDITOR|TERMINAL_PROMPT)$/;
				shift @t; shift @x; next;
			}
			if ($t[0] =~ /^(!|if|then|elif|else|do|while|until|\{|\}|fi|done|in|esac)$/) { shift @t; shift @x; next }
			last;
		}
		return $cwd unless @t;
		unless (plain_prog($t[0], $x[0])) { refuse "The program name $t[0] is built by the shell, so the guard can\x27t tell what runs. Run the program by a plain name or path."; return $cwd }
		my $prog = base($t[0]);
		my @a = @t[1 .. $#t]; my @ax = @x[1 .. $#x];
		if ($vars{$prog} && (grep({ /CLAUDE/ } @a) || $strict && grep({ $_ } @ax))) { refuse $cc; return $cwd }
		# Code built at run time can\x27t be read.
		if ($exec{$prog} && grep { $_ } @ax) { refuse "$prog with \$, backticks, \$(...) or <(...) runs code built at run time, which the guard can\x27t read. Run the commands themselves."; return $cwd }
		if ($shell{$prog} && $c->{piped} && !plain_cat($c->{prev})) { refuse "A pipe into a shell runs commands the guard can\x27t see. Run them directly."; return $cwd }
		if ($prog eq "xargs") {
			my @r = @a; while (@r && $r[0] =~ /^-/) { my $o = shift @r; last if $o eq "--";
				shift @r if $o =~ /^(-[ILnPsdEaJRS]|--(max-args|max-lines|max-procs|max-chars|delimiter|eof|arg-file|replace|process-slot-var))$/ }
			my $p = base($r[0]);
			if (defined $r[0] && ($exec{$p} || $p =~ /^(git|gh)(-|$)/)) { refuse "xargs builds a command from its input, so the guard can\x27t read it. Run the command itself."; return $cwd }
			refuse "xargs $p: $own" if $strict && !(defined $r[0] && $text{$p});
			return $cwd;
		}
		if ($prog eq "find") {
			for my $k (0 .. $#a) {
				next unless $a[$k] =~ /^-(exec|execdir|ok|okdir)$/;
				my $p = base($a[$k + 1]);
				if ($exec{$p} || $p =~ /^(git|gh)(-|$)/ || $ax[$k + 1] || $strict && !$text{$p}) { refuse "find $a[$k] $p can hide a command from the guard. Run it directly."; return $cwd }
			}
			return $cwd;
		}
		if ($prog eq "cd" || $prog eq "pushd") { my ($d) = grep { !/^-[LPe@]*$/ } @a; return abs_dir($cwd, $d // $ENV{HOME}) }
		if ($prog =~ /^git(-|$)/) { git_command(\@t, \@x, $cwd, $envcfg); return $cwd }
		if ($prog eq "gh") { gh_command(\@t, \@x); return $cwd }
		return $cwd unless $strict;
		return $cwd if $text{$prog} || $prog eq "command" && ($a[0] // "") =~ /^-[vV]$/;
		return $cwd if $prog eq "set" && !grep { !/^([-+][euxo]+|pipefail|errexit|nounset|xtrace)$/ } @a;
		if ($run{$prog}) { refuse "$prog with git or gh in its words can hide them from the guard. Run git and gh themselves." if mentions_git(@a) || grep { /CLAUDECODE|GIT_/ } @a; return $cwd }
		refuse "$prog: $own";
		return $cwd;
	}

	my %git_flag = map { $_ => 1 } qw(--no-pager -P --bare --no-replace-objects --literal-pathspecs --glob-pathspecs --noglob-pathspecs
		--icase-pathspecs --no-optional-locks --no-advice -p --paginate --no-lazy-fetch --version --help);
	my %git_builtin = map { $_ => 1 } qw(status log diff show add rm mv restore switch checkout branch fetch pull merge rebase reset stash
		tag rev-parse rev-list ls-files ls-tree ls-remote grep blame config remote worktree cherry-pick revert clean init clone describe
		shortlog reflog notes submodule bisect apply am format-patch for-each-ref cat-file symbolic-ref merge-base name-rev show-ref var
		help version range-diff whatchanged sparse-checkout maintenance gc fsck count-objects archive bundle check-ignore check-attr
		commit push);
	sub git_command { my ($t, $x, $cwd, $envcfg) = @_; my @t = @$t; my @x = @$x;
		if ($t[0] =~ m{(^|/)git-(.+)$}) { refuse "Run git $2 rather than git-$2, so the guard can read it."; return }
		my ($dir, $cfg, $i) = ($cwd, 0, 1);
		while ($i < @t && $t[$i] =~ /^-/) {
			my $o = $t[$i];
			if ($o eq "-C") { $dir = abs_dir($dir, $t[++$i] // ".") }
			elsif ($o =~ /^-c/ || $o =~ /^--(config-env|git-dir|work-tree|exec-path|namespace|super-prefix)/) { $cfg = 1; $i++ if $o eq "-c" || ($o !~ /=/ && $o !~ /^-c./) }
			elsif (!$git_flag{$o}) { refuse "git $o: run git without it, so the guard can read the command."; return }
			$i++;
		}
		my $sub = $t[$i] // ""; my @rest = @t[($i + 1) .. $#t]; my @rx = @x[($i + 1) .. $#t];
		if ($x[$i] // 0) { refuse "The git command name comes from a variable or a substitution. $plain"; return }
		# A git alias (or one -c defines) can hide a push or a --no-verify. An alias for commit or push is checked as one.
		if ($sub ne "" && !$git_builtin{$sub}) {
			if ($cfg) { refuse "git -c or --git-dir with \"$sub\" can define an alias that pushes. Run the git command itself."; return }
			my $alias = `git -C \Q$dir\E config --get alias.\Q$sub\E 2>/dev/null`; chomp $alias;
			if ($alias =~ /^\s*(push|commit)\b(.*)$/s) { my @aw = split " ", $2; ($sub, @rest) = ($1, @aw, @rest); @rx = ((0) x @aw, @rx) }
			if ($alias =~ /no-verify|^\s*!/ || $sub ne "push" && $alias =~ /\bpush\b/) { refuse "The git alias \"$t[$i]\" runs \"$alias\". Run the git command itself."; return }
		}
		return unless $sub eq "push" || $sub eq "commit";
		if ($cfg) { refuse "git -c, --git-dir or --work-tree with $sub can switch off the hooks. Run plain git $sub."; return }
		if (grep { $_ } @x) { refuse "git $sub with \$, backticks, \$(...), globs or {a,b} in its words can hide an option from the guard. $plain"; return }
		if ($envcfg) { refuse "git $sub with a GIT_ variable can switch off the hooks. Run plain git $sub."; return }
		if ($sub eq "commit") {
			refuse "git commit --no-verify skips the repo hooks. Commit without it." if grep { opt($_, "--no-verify", 6) || /^-[a-zA-Z]*n[a-zA-Z]*$/ } @rest;
			return;
		}
		for (@rest) {
			if (opt($_, "--no-verify", 6)) { refuse "git push --no-verify skips the push guard." }
			elsif (/^--fo/ || /^-[a-zA-Z]*f[a-zA-Z]*$/) { refuse "Force-pushes are off: add a commit on top instead." }
			elsif (opt($_, "--delete", 4) || opt($_, "--mirror", 4) || opt($_, "--all", 4) || opt($_, "--tags", 4) || opt($_, "--prune", 5)
				|| /^-[a-zA-Z]*d[a-zA-Z]*$/) { refuse "git push $_ pushes or deletes refs other than your task branch." }
			elsif (/^[+:]/) { refuse "The refspec $_ force-pushes or deletes." }
		}
		my $hooks = `git -C \Q$dir\E rev-parse --path-format=absolute --git-path hooks 2>/dev/null`; chomp $hooks;
		unless ($hooks ne "" && same_file("$hooks/pre-push", $pre_push)) {
			refuse "The repo at $dir has no cyberdeck push guard, so a push from it could reach its default branch. "
				. "For a change in another repo: make a task branch there, run \"$installer\" \"$dir\" once, then push "
				. "the task branch and open a PR in that repo. Never push its default branch.";
		}
	}

	my %gh_read = (pr => qr/^(view|list|ls|checks|diff|status)$/, issue => qr/^(view|list|ls|status)$/,
		run => qr/^(view|list|ls|watch|download)$/, workflow => qr/^(view|list|ls)$/, repo => qr/^(view|list|ls)$/,
		release => qr/^(view|list|ls|download)$/, label => qr/^(list|ls)$/, variable => qr/^(list|ls|get)$/,
		secret => qr/^(list|ls)$/, cache => qr/^(list|ls)$/, ruleset => qr/^(list|ls|view|check)$/, gist => qr/^(view|list|ls)$/,
		extension => qr/^(list|ls)$/, alias => qr/^(list|ls)$/, config => qr/^(get|list)$/, auth => qr/^status$/, org => qr/^list$/,
		search => qr//, status => qr//, browse => qr//, help => qr//, version => qr//);
	my %gh_write = (pr => qr/^(create|edit|comment|checkout|ready|close|reopen)$/, issue => qr/^(create|comment|edit|close|reopen)$/,
		run => qr/^(rerun|cancel)$/, repo => qr/^clone$/);
	sub gh_command { my ($t, $x) = @_; my @t = @$t; my @x = @$x;
		# The label: --label, --add-label, and a short -l alone, attached (-lx, -l=x) or at the end of a group (-dl x).
		for (my $i = 1; $i < @t; $i++) {
			my $v;
			if ($t[$i] =~ /^--(?:add-)?label(?:=(.*))?$/) { $v = defined $1 ? $1 : ($t[++$i] // "") }
			elsif ($t[$i] =~ /^-[a-zA-Z]*l(.*)$/) { $v = length $1 ? $1 : ($t[++$i] // ""); $v =~ s/^=// }
			else { next }
			if (grep { lc($_) eq $label } split /,/, $v) { refuse "Only the owner adds the $label label."; last }
		}
		# The command name: the words before any option but -R. gh would read another option there as taking a value,
		# so the guard and gh could disagree on the name.
		my (@w, @wx);
		for (my $i = 1; $i < @t && @w < 2; $i++) {
			if ($t[$i] =~ /^(-R|--repo|--hostname)$/) { $i++; next }
			next if $t[$i] =~ /^(--repo|--hostname)=/;
			if ($t[$i] =~ /^-/) {
				return if $i == $#t && $t[$i] =~ /^(-h|--help|--version)$/;
				refuse "gh: put options after the command name (gh pr view 3 --json title), so the guard reads the same command gh runs."; return;
			}
			push @w, $t[$i]; push @wx, $x[$i];
			last if $t[$i] eq "api";
		}
		my ($sub, $act) = map { $_ // "" } @w[0, 1];
		if (grep { $_ } @wx) { refuse "The gh command name comes from a variable or a substitution. $plain"; return }
		return if $sub eq "";
		if ($sub eq "pr" && $act eq "merge") { refuse "gh pr merge: only the owner merges."; return }
		if ($sub eq "api") { gh_api(\@t, \@x); return }
		return if $gh_read{$sub} && $act =~ $gh_read{$sub};
		return if @t <= 4 && $t[-1] =~ /^(-h|--help)$/;
		unless ($gh_write{$sub} && $act =~ $gh_write{$sub}) {
			refuse "gh $sub $act isn\x27t one a session runs: it can tag, delete or change the repo\x27s settings. Ask the owner."; return }
		refuse "gh $sub $act with \$, backticks, \$(...), globs or {a,b} in its words can hide an option from the guard. $plain" if grep { $_ } @x;
	}

	sub gh_api { my ($t, $x) = @_; my @t = @$t; my @x = @$x;
		# A glob or {a,b} becomes several words, so the guard cannot tell which are options.
		if (grep { $x[$_] && $t[$_] =~ /[*?\[]|\{[^{}]*(,|\.\.)[^{}]*\}/ } 0 .. $#t) { refuse "gh api with a glob or {a,b} can hide an option from the guard. $plain"; return }
		# Short options can be grouped (-iXPUT is -i -X PUT), so split them the way gh does.
		my @n;
		for (my $i = 2; $i < @t; $i++) {
			my ($o, $e) = ($t[$i], $x[$i]);
			if ($o =~ /^-([a-zA-Z].*)$/s) {
				my $g = $1;
				while (length $g) {
					my $ch = substr($g, 0, 1, "");
					if ($ch =~ /[XfFHqtp]/) {
						my ($v, $ve) = length $g ? ($g =~ s/^=//r, $e) : ($t[++$i] // "", $x[$i] // 0);
						push @n, ["-$ch", 0], [$v, $ve]; $g = "";
					} else { push @n, ["-$ch", 0] }
				}
			} else { push @n, [$o, $e] }
		}
		my ($method, $writes, $input, $endpoint, $flagged, @fields) = ("", 0, 0, "", 0);
		for (my $i = 0; $i < @n; $i++) {
			my ($o, $e) = @{$n[$i]};
			my $val = sub { my $v = $n[++$i] // ["", 0]; $flagged ||= $v->[1]; return $v->[0] };
			if ($o eq "-X" || $o eq "--method") { $method = uc $val->() }
			elsif ($o =~ /^--method=(.*)$/) { $method = uc $1; $flagged ||= $e }
			elsif ($o eq "-f" || $o eq "-F" || $o eq "--field" || $o eq "--raw-field") { $writes = 1; push @fields, $val->() }
			elsif ($o =~ /^--(?:raw-)?field=(.*)$/s) { $writes = 1; push @fields, $1; $flagged ||= $e }
			elsif ($o =~ /^--input(=|$)/) { $writes = $input = 1; $i++ unless $o =~ /=/ }
			elsif ($o =~ /^(-H|--header|-q|--jq|-t|--template|--cache|--hostname|-p|--preview)$/) { $i++ }
			elsif ($o !~ /^-/ && $endpoint eq "") { $endpoint = $o; $flagged ||= $e }
			else { $flagged ||= $e }
		}
		$method = $writes ? "POST" : "GET" if $method eq "";
		(my $ep = $endpoint) =~ s{^/}{}; $ep =~ s{\?.*}{};
		if ($ep eq "graphql") {
			refuse "gh api graphql mutations are off. Use gh pr create or gh pr edit." if grep { /mutation/i } @fields, @t;
			refuse "gh api graphql with a query from a file, a variable or a substitution can hide a mutation. Pass the query inline, in single quotes." if $input || $flagged || grep { /^[^=]*=@/ } @fields;
			return;
		}
		return if ($method eq "GET" || $method eq "HEAD") && !$writes;
		if ($flagged) { refuse "gh api with \$, backticks or \$(...) in its method, fields or endpoint can hide a write. $plain"; return }
		my $repo = qr{repos/[^/]+/[^/]+};
		return if $method eq "POST" && $ep =~ m{^$repo/(pulls|issues/\d+/comments)$};
		return if $method eq "PATCH" && $ep =~ m{^$repo/(pulls/\d+|issues/comments/\d+)$};
		refuse "gh api $method $endpoint changes GitHub beyond opening or editing a PR and its comments. Ask the owner.";
	}

	# Two passes: the first finds every word (decoded) and heredoc, to decide whether the call touches git or gh.
	my $cmd = $ENV{GUARD_COMMAND}; my $cwd = $ENV{GUARD_CWD} || ".";
	scan($cmd, 0, undef, $cwd);
	(my $raw = $cmd) =~ s/[\x27"\\]//g;
	$strict = mentions_git($raw, @seen) ? 1 : 0;
	$collect = 0;
	scan($cmd, 0, undef, $cwd);
	my %seen; print join(" ", grep { length && !$seen{$_}++ } @why);
')
[ -n "$why" ] || exit 0
jq -n --arg why "cyberdeck push guard: $why" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
exit 0
