#!/usr/bin/env bash
# PreToolUse hook for Bash. Refuses the git and GitHub commands only the owner should run. It stops a slip by a
# cooperative agent, not a hostile one: the pre-push hook checks the refs themselves, and the main alarm reports anything
# that lands on main. Rather than read every shell form, it allows only plain ones around git:
# - A Bash call that mentions git or gh (after quotes, \-escapes and $'...' are undone) may hold only git, gh and cd
#   commands, and commands that only print or read (echo, cat, grep, head, jq, and sed, awk and find in forms that write
#   nothing ...), joined by &&, ||, ;, newlines and pipes, or in a plain for loop. Anything else in it (npm, a shell,
#   xargs, an assignment ...) is refused: run it in its own call.
# - A call that mentions CLAUDECODE, which the pre-push hook reads, may hold only git, gh and those readers.
# - git push, git commit and gh writes take only plain words: no $, backticks, $(...), $'...', globs or {a,b}. A message
#   or PR body from "$(cat <<'EOF' ... EOF)" is plain text.
# In any call it refuses:
# - a program name the shell builds ($X, =git, $'...', git-push), and code built at run time: eval or a shell given $,
#   $(...) or <(...), a shell's -c string that breaks these rules, xargs or find -exec running a shell, git or gh, and a
#   pipe into a shell (except from cat with a quoted heredoc, which the guard reads)
# - git -c, --git-dir and other global options but -C and a few plain flags, git config for keys that run a program or
#   hooks, rebase --exec, submodule foreach and bisect run, --no-verify on any git command, a git alias that pushes, git
#   push with --force (any kind), --delete, --mirror, --all, --tags or a +/: refspec, git's shortened long options
#   (--no-verif), and a push from a repo whose pre-push hook isn't the kit's push guard (pre-push.sh)
# - gh pr merge, gh commands other than the ones a session needs (PRs, issues, runs and reads), gh options before the
#   command name other than -R, gh api writes other than opening or editing a PR or its comments or re-running a check, gh api graphql
#   mutations, and the owner-only tests-removed-ok label
# - a PR opened as a draft (gh pr create --draft, a REST call with draft=true) or turned back into one: the PR review
#   skips drafts, so a draft would come back with no review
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
	my $draft = "Open the PR ready for review, never as a draft: the PR review skips drafts, so a draft comes back with no review.";
	my $plain = "Rewrite it as a plain command, with the values written out. For a message or a PR body, use a quoted heredoc, such as git commit -F - <<\x27EOF\x27.";
	my $own = "A Bash call that mentions git or gh may hold only git, gh, cd and commands that print or read (echo, cat, grep, head, jq, sed -n, find). Run the rest in its own call, without the words git or gh, or ask the owner to run it.";
	my $cc = "The pre-push hook reads CLAUDECODE to tell Claude Code from the owner, so a command can\x27t change it. To read a value, use echo \"\$NAME\" or printenv NAME, on its own or next to git and gh.";
	my @why;
	our ($collect, $strict, $cc_call, @seen) = (1, 0, 0);
	sub refuse { push @why, @_ unless $collect }
	sub abs_dir { my ($base, $d) = @_; $d =~ s{^~(?=/|$)}{$ENV{HOME}}; $d = "$base/$d" unless $d =~ m{^/}; return $d }
	sub same_file { my ($a, $b) = @_; open my $x, "<", $a or return 0; open my $y, "<", $b or return 0;
		local $/; return <$x> eq <$y> }
	sub mentions_git { return grep { /(^|[^\w.-])(git|gh)([^\w.-]|$)/ } @_ }
	# CLAUDECODE, or a piece of it, but not the usual CLAUDE_PROJECT_DIR or CLAUDE.md.
	sub mentions_cc { return grep { /CLAUDE(?!_PROJECT_DIR|_CODE_OAUTH_TOKEN|\.md|\.local\.md)/ } @_ }
	sub base { (my $p = shift // "") =~ s{.*/}{}; return $p }
	# git takes any unique start of a long option, so --no-verif is --no-verify.
	sub opt { my ($w, $long, $min) = @_; (my $o = $w) =~ s/=.*//; return length($o) >= $min && index($long, $o) == 0 }
	# $\x27...\x27 quoting, decoded the way the shell does.
	sub ansi { my $s = shift; my %e = (n => "\n", t => "\t", r => "\r", e => "\e", a => "\a", b => "\b", f => "\f", v => "\x0b");
		$s =~ s{\\(?:x([0-9a-fA-F]{1,2})|([0-7]{1,3})|u([0-9a-fA-F]{1,4})|(.))}{defined $1 ? chr(hex $1) : defined $2 ? chr(oct $2) : defined $3 ? chr(hex $3) : ($e{$4} // $4)}ges;
		return $s }

	my %shell = map { $_ => 1 } qw(sh bash zsh dash ksh mksh yash ash fish csh tcsh busybox);
	# Programs that run their arguments, or other code.
	my %wrap = map { $_ => 1 } qw(exec builtin command env nohup nice timeout gtimeout time sudo doas su parallel watch xcrun arch
		noglob nocorrect script setsid chroot flock caffeinate unbuffer nsenter runuser chrt taskset stdbuf ionice);
	# Allowed next to git or gh: commands that only print, read or test.
	my %reader = map { $_ => 1 } qw(echo cat head tail wc sort uniq cut tr grep egrep fgrep rg ls pwd true false test [ jq diff
		cmp column nl basename dirname sleep printenv od seq stat);
	# Programs that can also write files or run code: allowed next to git or gh only in a form that does neither.
	sub plain_read { my ($prog, $a, $ax) = @_; my @a = @$a;
		# A word the shell fills in, such as $(echo -delete), can become an option, so only written words count.
		return 0 if grep { $_ } @$ax;
		if ($prog eq "find") { return (grep { /^-(exec|ok|delete|fprint|fls)/ } @a) ? 0 : 1 }
		if ($prog eq "base64") { return (grep { !/^(-d|-D|--decode|-w|-b|-i|--input|\d+)$/ && /^-/ } @a) ? 0 : 1 }
		return 0 unless $prog eq "sed" || $prog eq "awk";
		my ($script, $k);
		for ($k = 0; $k < @a; $k++) {
			if ($prog eq "sed") { next if $a[$k] =~ /^-[nEru]+$/; if ($a[$k] eq "-e") { $k++; last } }
			else { next if $a[$k] =~ /^-F./; if ($a[$k] eq "-F") { $k++; next } }
			last;
		}
		return 0 if $k > $#a || $ax->[$k] || $a[$k] =~ /^-/;
		$script = $a[$k];
		return 0 if grep { /^-/ } @a[($k + 1) .. $#a];
		# awk: no output to a file or a command, no system() or getline.
		return $script !~ /[|>\@]|system|getline|close/ ? 1 : 0 if $prog eq "awk";
		# sed: print, delete or quit on lines, or a substitution with only the g, p, i or number flags (w and e write or run).
		# A delimiter inside [...] ends the pattern for GNU sed and not for macOS sed, so refuse it.
		return 0 if $script =~ m{\[\^?\]?[^\]]*[/|#,;]};
		my $at = qr{(?:\d+|\$|/[^/\n]*/)(?:,(?:\d+|\$|\+\d+|/[^/\n]*/))?!?};
		for (split /\s*;\s*/, $script) {
			next if /^\s*$at?\s*[pdq=]\s*$/ || m{^\s*$at?\s*s([/|#,])(?:(?!\1).)*\1(?:(?!\1).)*\1[gpiI\d]*\s*$};
			return 0;
		}
		return 1;
	}
	# Variables only the shell may set around git.
	my %env_ok = map { $_ => 1 } qw(GIT_PAGER GH_PAGER PAGER NO_COLOR GIT_TERMINAL_PROMPT GH_PROMPT_DISABLED LC_ALL LANG TZ);
	# Reads a script the way the shell does, from position $i up to the character $stop (or the end). Each word
	# remembers whether the shell expands it ($, backticks, $(...), $\x27...\x27, globs, {a,b}), and each simple command its
	# heredocs, its herestrings and the command piped into it. Returns the position after $stop, the folder the script
	# ends in, and its commands.
	sub scan { my ($s, $i, $stop, $cwd) = @_;
		my (@words, @exps, @globs, @uqxs, @docs, @cmds); my $uqx = 0;
		my ($w, $exp, $uq, $inword, $redirect, $bad, $piped, $prev, $herestr, $hd_next) = ("", 0, "", 0, 0, 0, 0, undef, 0, undef);
		my $n = length $s;
		my $flush = sub {
			if ($inword) {
				# A glob, {a,b} or a leading = (zsh) changes the word, and a ( inside a word is a zsh qualifier or =(...).
				my $glob = $uq =~ /\(/ ? 2 : $uq =~ /[*?\[]/ || $uq =~ /\{[^{}]*(,|\.\.)[^{}]*\}/ || $uq =~ /^=/ ? 1 : 0;
				$exp = 1 if $glob;
				if ($redirect) { $redirect = 0 }
				elsif ($herestr) { push @docs, {body => $w, quoted => !$exp, herestr => 1}; push @seen, $w; $herestr = 0 }
				else { push @words, $w; push @exps, $exp; push @globs, $glob; push @uqxs, $uqx; push @seen, $w }
			}
			($w, $exp, $uq, $inword, $uqx) = ("", 0, "", 0, 0);
		};
		my $end = sub { my ($next_piped) = @_;
			$flush->();
			my $c;
			if (@words || @docs) {
				$c = {words => [@words], exps => [@exps], globs => [@globs], uqxs => [@uqxs], docs => [@docs], piped => $piped, prev => ($piped ? $prev : undef), bad => $bad};
				push @cmds, $c; $cwd = command($c, $cwd);
			}
			(@words, @exps, @globs, @uqxs, @docs) = (); $bad = 0; $piped = $next_piped; $prev = $c;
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
			if (substr($s, $i + 1, 2) eq "((") { my $j = arith($s, $i + 1); if (defined $j) { $i = $j; $w .= "\$((...))"; $exp = 1; $inword = 1; return 1 } }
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
			if ($c eq "\$") { $inword = 1; $uqx = 1 if substr($s, $i + 1, 2) ne "((" && substr($s, $i + 1, 1) =~ /[A-Za-z_{0-9@*#?\$!=~^(-]/; next if $dollar->(0); $w .= $c; $uq .= $c; $i++; next }
			if ($c eq "`") { (my $j) = scan($s, $i + 1, "`", $cwd); $i = $j; $w .= "`...`"; $exp = 1; $uqx = 1; $inword = 1; next }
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
			if ($c eq "(" && !$inword && substr($s, $i + 1, 1) eq "(") { my $j = arith($s, $i); if (defined $j) { $i = $j; next } }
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
					while ($i < $n && substr($s, $i, 1) !~ /[\s;&|<>()]/) {
						my $d = substr($s, $i, 1);
						if ($d eq "\$" && substr($s, $i + 1, 1) eq "\x27") { my $j = index($s, "\x27", $i + 2); $j = $n if $j < 0;
							$quoted = 1; $delim .= ansi(substr($s, $i + 2, $j - $i - 2)); $i = $j + 1; next }
						if ($d eq "\$" && substr($s, $i + 1, 1) eq "\"") { $i++; next }
						if ($d eq "\\") { $quoted = 1; $delim .= substr($s, $i + 1, 1); $i += 2; next }
						if ($d =~ /[\x27"]/) { $quoted = 1; my $j = index($s, $d, $i + 1); $j = $n if $j < 0; $delim .= substr($s, $i + 1, $j - $i - 1); $i = $j + 1; next }
						$delim .= $d; $i++;
					}
					my $k = defined $hd_next ? $hd_next : do { my $j = index($s, "\n", $i); $j < 0 ? $n : $j + 1 };
					my $body = "";
					while ($k < $n) {
						my $j = index($s, "\n", $k); my $line = $j < 0 ? substr($s, $k) : substr($s, $k, $j - $k);
						$k = $j < 0 ? $n : $j + 1;
						$line =~ s/^\t+// if $dash;
						last if $line eq $delim;
						$body .= "$line\n";
					}
					$hd_next = $k;
					push @docs, {body => $body, quoted => $quoted}; push @seen, $body;
					# The shell runs the $(...) and backticks in an unquoted body.
					if (!$quoted && $body =~ /\$\(|`|\$\{/) { (my $b = $body) =~ s/"/\\"/g; scan("\"$b\"", 0, undef, $cwd) }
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

	# $((...)) and ((...)): arithmetic, not commands. Returns the position after the closing )), or undef when the
	# parens don\x27t close as )), which the shell reads as nested subshells. The shell runs $(...), backticks and
	# ${X:=...} inside arithmetic, so those are refused there.
	sub arith { my ($s, $i) = @_; my $depth = 0;
		for (my $k = $i; $k < length $s; $k++) {
			my $ch = substr($s, $k, 1);
			$depth++ if $ch eq "("; $depth-- if $ch eq ")";
			if ($depth == 0) {
				return undef unless substr($s, $k - 1, 2) eq "))";
				my $body = substr($s, $i + 2, $k - $i - 3);
				refuse "Arithmetic with \$(...), backticks, \${...} or CLAUDE in it runs code. Work the number out in its own call."
					if $body =~ /\$\(|`|\$\{/ || mentions_cc($body);
				return $k + 1;
			}
		}
		return undef;
	}
	sub script { my ($s, $cwd) = @_; scan($s, 0, undef, $cwd) }

	# A program name the shell doesn\x27t change: plain characters, maybe after a folder the shell fills in ($VAR/,
	# "$(...)"/). Never git or gh in any form but the plain name.
	sub plain_prog { my ($w, $e) = @_;
		return 1 if $w =~ /^(\[\[?|:)$/;
		return 0 if base($w) =~ /^(git|gh)-/;
		return $w =~ m{^(~/)?[A-Za-z0-9_./+:@%-]+$} unless $e;
		return $w =~ m{/[A-Za-z0-9_.+:@%-]+$} && $w !~ m{[`]} && base($w) !~ /^(git|gh)$/;
	}
	sub plain_cat { my ($c) = @_; return $c && "@{$c->{words}}" eq "cat" && @{$c->{docs}} == 1 && $c->{docs}[0]{quoted} }
	# A whole word the shell fills in at run time, which could become any program or option.
	sub dynamic { my ($w, $e) = @_; return $e && $w =~ /^(\$|`|<\()/ }

	# Checks one simple command. Returns the folder the next command runs in.
	sub command { my ($c, $cwd) = @_;
		my @t = @{$c->{words}}; my @x = @{$c->{exps}}; my @g = @{$c->{globs}}; my @u = @{$c->{uqxs}};
		if ($c->{bad} && ($strict || $cc_call)) { refuse "A quote or a bracket never closes, so the guard can\x27t read the command. Fix the quoting."; return $cwd }
		my $envcfg = 0;
		while (@t) {
			if ($t[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)(\[[^\]]*\])?\+?=(.*)$/s) {
				my ($name, $value) = ($1, $3);
				if (mentions_cc($name, $value)) { refuse $cc; return $cwd }
				if ($strict && !$env_ok{$name}) { refuse "$name=: $own"; return $cwd }
				shift @t; shift @x; shift @g; shift @u; next;
			}
			if ($t[0] =~ /^(!|if|then|elif|else|do|while|until|\{|\}|fi|done)$/) { shift @t; shift @x; shift @g; shift @u; next }
			last;
		}
		return $cwd unless @t;
		unless (plain_prog($t[0], $x[0])) { refuse "The program name $t[0] is built by the shell, so the guard can\x27t tell what runs. Run the program by its plain name."; return $cwd }
		my $prog = base($t[0]);
		if ($prog =~ /^(git|gh)$/i && $prog !~ /^(git|gh)$/) { refuse "Run $prog by its lowercase name."; return $cwd }
		my @a = @t[1 .. $#t]; my @ax = @x[1 .. $#x];
		# An empty environment drops CLAUDECODE, which the pre-push hook reads.
		if ($prog =~ /^(sudo|doas|su|runuser)$/ || $prog eq "env" && grep({ /^(-i|-|--ignore-environment|-[a-zA-Z]*i[a-zA-Z]*)$/ } @a)
			|| $prog eq "exec" && grep({ /^-[a-zA-Z]*c/ } @a)) { refuse $cc; return $cwd }
		if ($wrap{$prog} && !($prog eq "command" && ($a[0] // "") =~ /^-[vV]$/) && grep { base($_) =~ /^(git|gh)(-|$)/i } @a) {
			refuse "$prog with git or gh in it hides the command from the guard. Run git or gh by itself."; return $cwd }
		my $is_git = $prog eq "git" || $prog eq "gh";
		if ($cc_call && !$is_git && !$reader{$prog}) { refuse $cc; return $cwd }
		if ($strict && grep { $_ == 2 } @g) { refuse "A ( inside a word runs code in zsh. Write it without one."; return $cwd }
		if ($prog eq "command" && ($a[0] // "") =~ /^-[vV]$/) { return $cwd }
		if ($prog eq "cd" || $prog eq "pushd") { my ($d) = grep { !/^-[LPe@]*$/ } @a; return abs_dir($cwd, $d // $ENV{HOME}) }
		if ($prog eq "popd") { return $cwd }
		# Code built at run time, in any call.
		if ($prog eq "eval") {
			if (grep { $_ } @ax) { refuse "eval of \$, backticks or \$(...) runs code built at run time. Run the commands themselves."; return $cwd }
			script(join(" ", @a), $cwd);
		}
		if ($shell{$prog}) {
			if ($c->{piped} && !plain_cat($c->{prev})) { refuse "A pipe into a shell runs commands the guard can\x27t see. Run them directly."; return $cwd }
			for my $k (0 .. $#a) {
				if (dynamic($a[$k], $ax[$k])) { refuse "$prog given \$, \$(...) or <(...) runs code built at run time. Run the commands themselves."; return $cwd }
				if ($a[$k] =~ /^-[a-zA-Z]*c[a-zA-Z]*$/ && defined $a[$k + 1]) {
					if ($ax[$k + 1]) { refuse "$prog -c with \$ or \$(...) in its script runs code built at run time. Run the commands themselves."; return $cwd }
					script($a[$k + 1], $cwd); last;
				}
			}
			script($_->{body}, $cwd) for @{$c->{docs}};
		}
		if (($prog eq "source" || $prog eq ".") && grep { /^<\(/ } @a) { refuse "source <(...) runs code built at run time. Run the commands themselves."; return $cwd }
		if ($wrap{$prog} && grep { dynamic($a[$_], $ax[$_]) } 0 .. $#a) { refuse "$prog with a word filled in at run time can hide the command it runs. Run the command itself."; return $cwd }
		if ($prog eq "xargs") {
			my @r = @a; while (@r && $r[0] =~ /^-/) { my $o = shift @r; last if $o eq "--";
				shift @r if $o =~ /^(-[ILnPsdEaJRS]|--(max-args|max-lines|max-procs|max-chars|delimiter|eof|arg-file|replace|process-slot-var))$/ }
			my $p = base($r[0]);
			if (defined $r[0] && ($shell{$p} || $wrap{$p} || $p =~ /^(eval|source|\.|git|gh)$/ || $p =~ /^(git|gh)-/)) {
				refuse "xargs $p builds a command from its input, so the guard can\x27t read it. Run the command itself."; return $cwd }
		}
		if ($prog eq "find") {
			for my $k (0 .. $#a) {
				next unless $a[$k] =~ /^-(exec|execdir|ok|okdir)$/;
				my $p = base($a[$k + 1]);
				if ($shell{$p} || $wrap{$p} || $p =~ /^(eval|source|\.|git|gh)$/ || $p =~ /^(git|gh)-/ || $ax[$k + 1]) {
					refuse "find $a[$k] $p can hide a command from the guard. Run it directly."; return $cwd }
			}
		}
		if ($prog eq "git") { git_command(\@t, \@x, \@g, $cwd, \@u); return $cwd }
		if ($prog eq "gh") { gh_command(\@t, \@x, \@g, \@u); return $cwd }
		return $cwd unless $strict;
		if ($reader{$prog} || plain_read($prog, \@a, \@ax)) { return $cwd }
		# A for loop: its words are data, and each command in its body is checked on its own.
		if ($prog eq "for" && @a && $a[0] =~ /^[a-z][a-z0-9_]*$/ && ($a[1] // "in") eq "in") { return $cwd }
		# The guard itself only reads its input and prints a decision, so setup can try it on a push.
		if ($t[0] eq ".claude/hooks/bash-guard.sh" && !$x[0]) { return $cwd }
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
	sub git_command { my ($t, $x, $g, $cwd, $u) = @_; my @t = @$t; my @x = @$x; my @u = @{$u // []};
		my ($dir, $i) = ($cwd, 1);
		while ($i < @t && $t[$i] =~ /^-/) {
			my $o = $t[$i];
			if ($o eq "-C") { $dir = abs_dir($dir, $t[++$i] // ".") }
			elsif (!$git_flag{$o}) { refuse "git $o can change which hooks or config git uses. Run git without it."; return }
			$i++;
		}
		my $sub = $t[$i] // ""; my @rest = @t[($i + 1) .. $#t]; my @rx = @x[($i + 1) .. $#t];
		if ($x[$i] // 0) { refuse "The git command name comes from a variable or a substitution. $plain"; return }
		# A git alias can hide a push or a --no-verify. An alias for commit or push is checked as one.
		if ($sub ne "" && !$git_builtin{$sub}) {
			my $alias = `git -C \Q$dir\E config --get alias.\Q$sub\E 2>/dev/null`; chomp $alias;
			if ($alias =~ /^\s*(push|commit)\b(.*)$/s) { my @aw = split " ", $2; ($sub, @rest) = ($1, @aw, @rest); @rx = ((0) x @aw, @rx) }
			if ($alias =~ /no-verify|^\s*!/ || $sub ne "push" && $alias =~ /\bpush\b/) { refuse "The git alias \"$t[$i]\" runs \"$alias\". Run the git command itself."; return }
		}
		if (grep { $_ } @u[($i + 1) .. $#t]) { refuse "An unquoted \$ or \$(...) in a git word can split into options. Put it in double quotes."; return }
		if (grep { opt($_, "--no-verify", 6) } @rest) { refuse "git $sub --no-verify skips the repo hooks. Run it without."; return }
		my $runs = sub { my @o = @_; return grep { my $w = $_; grep { opt($w, $_, 4) } @o } @rest };
		if ($sub =~ /^(filter-branch|filter-repo|send-pack|http-push|receive-pack|upload-pack)$/
			or $sub eq "rebase" && ($runs->("--exec") || grep { /^-[a-zA-Z]*x/ && !/^--/ } @rest)
			or $sub eq "difftool" && ($runs->("--extcmd") || grep { /^-[a-zA-Z]*x/ && !/^--/ } @rest)
			or $sub eq "grep" && ($runs->("--open-files-in-pager") || grep { /^-[a-zA-Z]*O/ && !/^--/ } @rest)
			or $sub =~ /^(fetch|pull|clone|ls-remote|push|archive)$/ && $runs->("--upload-pack", "--receive-pack", "--exec")
			or $sub =~ /^(fetch|pull|clone|ls-remote)$/ && grep({ /^-[a-zA-Z]*u/ && !/^--/ } @rest)
			or $sub eq "submodule" && grep({ $_ eq "foreach" } @rest)
			or $sub eq "bisect" && ($rest[0] // "") eq "run") { refuse "git $sub runs a command the guard can\x27t read. Run the commands yourself."; return }
		if ($sub eq "config") {
			# Reads are fine. A write to a key that runs a program or switches off hooks is the owner\x27s.
			my @p; my $write = 0; my @r = @rest;
			while (@r) { my $w = shift @r;
				if ($w =~ /^(-f|--file|--blob|--type|--default|--comment|--value)$/) { shift @r; next }
				if ($w =~ /^--(add|replace-all|unset|unset-all|edit|rename-section|remove-section)$/ || $w eq "-e") { $write = 1; next }
				push @p, $w unless $w =~ /^-/ }
			my $key = $p[0] // "";
			if ($key =~ /^(set|unset|edit|rename-section|remove-section)$/) { $write = 1; $key = $p[1] // "" }
			elsif ($key =~ /^(get|list)$/) { $key = "" }
			elsif (@p >= 2) { $write = 1 }
			if ($write && $key =~ /(hookspath|fsmonitor|sshcommand|editor|pager|helper|^alias\.|external|textconv|clean|smudge|process|program|cmd|command|^include|^protocol|^uploadpack|^receive|askpass|proxy)/i) {
				refuse "git config for a key that runs a program or switches off hooks is the owner\x27s to change."; return }
		}
		return unless $sub eq "push" || $sub eq "commit";
		if (grep { $_ } @x) { refuse "git $sub with \$, backticks, \$(...), globs or {a,b} in its words can hide an option from the guard. $plain"; return }
		if ($sub eq "commit") {
			refuse "git commit -n skips the repo hooks. Commit without it." if grep { /^-[a-zA-Z]*n[a-zA-Z]*$/ } @rest;
			return;
		}
		for (@rest) {
			if (/^--fo/ || /^-[a-zA-Z]*f[a-zA-Z]*$/) { refuse "Force-pushes are off: add a commit on top instead." }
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
	sub gh_command { my ($t, $x, $g, $u) = @_; my @t = @$t; my @x = @$x;
		# The label: --label, --add-label, and a short -l alone, attached (-lx, -l=x) or at the end of a group (-dl x).
		for (my $i = 1; $i < @t; $i++) {
			my $v;
			if ($t[$i] =~ /^--(?:add-)?label(?:=(.*))?$/) { $v = defined $1 ? $1 : ($t[++$i] // "") }
			elsif ($t[$i] =~ /^-[a-zA-Z]*l(.*)$/) { $v = length $1 ? $1 : ($t[++$i] // ""); $v =~ s/^=// }
			else { next }
			if (grep { s/^\s*"?|"?\s*$//gr =~ /^\Q$label\E$/i } split /,/, $v) { refuse "Only the owner adds the $label label."; last }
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
		if ($sub eq "api") { gh_api(\@t, \@x, $g, $u); return }
		return if $gh_read{$sub} && $act =~ $gh_read{$sub};
		return if @t <= 4 && $t[-1] =~ /^(-h|--help)$/;
		unless ($gh_write{$sub} && $act =~ $gh_write{$sub}) {
			refuse "gh $sub $act isn\x27t one a session runs: it can tag, delete or change the repo\x27s settings. Ask the owner."; return }
		refuse "gh $sub $act with \$, backticks, \$(...), globs or {a,b} in its words can hide an option from the guard. $plain" if grep { $_ } @x;
		if ($sub eq "pr" && $act eq "create" && grep { /^--draft(=(?!false$).*)?$/ || /^-[a-zA-Z]*d[a-zA-Z]*$/ } @t) { refuse $draft }
		if ($sub eq "pr" && $act eq "ready" && grep { /^--undo/ } @t) { refuse $draft }
	}

	sub gh_api { my ($t, $x, $g, $u) = @_; my @t = @$t; my @x = @$x; my @g = @$g;
		if (grep { $_ } @{$u // []}) { refuse "An unquoted \$ or \$(...) in gh api can split into options and hide a write. Put it in double quotes."; return }
		# A glob or {a,b} becomes several words, so the guard cannot tell which are options.
		if (grep { $_ } @g) { refuse "gh api with a glob or {a,b} can hide an option from the guard. $plain"; return }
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
		# A word filled in at run time could become an option, so only a value after -f or -F, or an endpoint that starts
		# with plain text ("repos/$REPO/..."), may hold one.
		my ($method, $writes, $input, $endpoint, $flagged, $dyn, @fields) = ("", 0, 0, "", 0, 0);
		for (my $i = 0; $i < @n; $i++) {
			my ($o, $e) = @{$n[$i]};
			my $val = sub { my $v = $n[++$i] // ["", 0]; $flagged ||= $v->[1]; return $v->[0] };
			if ($o eq "-X" || $o eq "--method") { my $m = $n[$i + 1] // ["", 0]; $dyn ||= $m->[1]; $method = uc $val->() }
			elsif ($o =~ /^--method=(.*)$/) { $method = uc $1; $dyn ||= $e }
			elsif ($o eq "-f" || $o eq "-F" || $o eq "--field" || $o eq "--raw-field") { $writes = 1; push @fields, $val->() }
			elsif ($o =~ /^--(?:raw-)?field=(.*)$/s) { $writes = 1; push @fields, $1; $flagged ||= $e }
			elsif ($o =~ /^--input(=|$)/) { $writes = $input = 1; $i++ unless $o =~ /=/ }
			elsif ($o =~ /^(-H|--header|-q|--jq|-t|--template|--cache|--hostname|-p|--preview)$/) { $i++ }
			elsif ($o !~ /^-/ && $endpoint eq "") { $endpoint = $o; $dyn ||= dynamic($o, $e) }
			else { $dyn ||= $e }
		}
		if ($dyn) { refuse "gh api with a method or an option filled in at run time can hide a write. $plain"; return }
		$method = $writes ? "POST" : "GET" if $method eq "";
		(my $ep = $endpoint) =~ s{^/}{}; $ep =~ s{\?.*}{};
		if ($ep eq "graphql") {
			refuse "gh api graphql mutations are off. Use gh pr create or gh pr edit." if grep { /mutation/i } @fields, @t;
			refuse "gh api graphql with a query from a file, a variable or a substitution can hide a mutation. Pass the query inline, in single quotes." if $input || $flagged || grep { /^[^=]*=@/ } @fields;
			return;
		}
		# With -X GET, gh sends the fields as a query string.
		return if ($method eq "GET" || $method eq "HEAD") && !$input;
		if ($flagged || grep { $_ } @x) { refuse "gh api writes take plain words: no \$, backticks or \$(...). $plain"; return }
		my $repo = qr{repos/[\w.-]+/[\w.-]+};
		if ($ep =~ m{^$repo/pulls(/\d+)?$} && grep { /^draft=(?!false$)/ } @fields) { refuse $draft; return }
		return if $method eq "POST" && $ep =~ m{^$repo/(pulls|issues/\d+/comments)$};
		return if $method eq "PATCH" && $ep =~ m{^$repo/(pulls/\d+|issues/comments/\d+)$};
		# Re-running a check, as gh run rerun does where gh\x27s own API calls are blocked (cloud sessions).
		return if $method eq "POST" && $ep =~ m{^$repo/actions/(runs/\d+/(rerun|rerun-failed-jobs)|jobs/\d+/rerun)$};
		refuse "gh api $method $endpoint changes GitHub beyond opening or editing a PR and its comments, or re-running a check. Ask the owner.";
	}

	# Two passes: the first finds every word (decoded) and heredoc, to decide whether the call touches git or gh.
	my $cmd = $ENV{GUARD_COMMAND}; my $cwd = $ENV{GUARD_CWD} || ".";
	scan($cmd, 0, undef, $cwd);
	(my $raw = $cmd) =~ s/[\x27"\\]//g;
	$strict = mentions_git($raw, @seen) ? 1 : 0;
	$cc_call = mentions_cc($raw, @seen) ? 1 : 0;
	push @why, "Nested backticks can hide a command from the guard. Use \$(...)." if $strict && $cmd =~ /(?<!\\)`[^`]*\\`/;
	$collect = 0;
	scan($cmd, 0, undef, $cwd);
	my %seen; print join(" ", grep { length && !$seen{$_}++ } @why);
')
[ -n "$why" ] || exit 0
jq -n --arg why "cyberdeck push guard: $why" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $why}}'
exit 0
