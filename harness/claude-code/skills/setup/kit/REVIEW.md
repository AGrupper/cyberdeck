# Review rules

Both review layers follow these: `/code-review` in the session, and the review on the PR. The PR review reads this file from the default branch, so a PR can't change the rules that judge it.

- **Important** is a bug, a security hole, the change not doing what was asked (less, or more), a test left for the owner that the session could have run, a check in `.claude/skills/verify/` made weaker, a new output with no row there, or a message users see that says something false.
- **Nit** is anything else worth a line. At most 3, one line each. Nits are never fixed, because fixing them costs review rounds and has added regressions.
- **Pre-existing** is a problem the change didn't add. It goes in its own list in the PR, not into this change.
- Skip style and anything CI, lint or a hook already checks.
- Prove each finding with file:line before you report it. Report a class of bug once, with every place it occurs.
- Start with the count, such as "2 Important, 1 nit, 0 pre-existing". Say "Nothing to fix." when there's no Important finding.
- A fix covers the whole class. Re-review only the new commits, with the earlier findings in hand, and repeat none.
- Three rounds at most, across both layers. After the third, hand back with a rethink of the approach.
- Record each finding's answer in the PR: fixed, wrong, intentional or ignored.
