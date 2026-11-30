# cyberdeck

My own workflow kit for building software with coding agents: a lot of output, at very high quality.

**Status:** v0.1 in progress, not released. The four skills, the per-repo kit and the with/without eval cases (`PLAN.md` §3) are built. A release waits for the eval suite's release runs.

## Use it

```bash
/plugin marketplace add AGrupper/cyberdeck
/plugin install cyberdeck@cyberdeck
```

Then, inside the repo you want to work in:

| Command | What it does |
|---|---|
| `/cyberdeck:setup` | Writes the kit into the repo: `CLAUDE.md` sections, permissions and sandbox, 3 hooks, the `reviewer` and `log-reader` agents, a PR template, and an escaped-bugs log. Rerun it to update the kit. Add `parallel` or `github` for those files. |
| `/cyberdeck:make-verify` | Builds the repo's `verify` skill: a driver script that runs the app and checks each feature. |
| `/cyberdeck:brief <ask>` | Sizes an ask against the repo's risk tiers, and writes a brief with a done check that can fail. |
| `/cyberdeck:learn <what went wrong>` | Turns a repeated correction into the strongest check that works. `weekly` prunes the checks. |

The rules they all follow are in [`core/workflow.md`](core/workflow.md).

## What it will be

- **A harness-neutral core** (`core/`): the workflow rules and the skills, as plain markdown in the open `SKILL.md` format. Claude Code formats such as agents, hooks and settings live in `harness/claude-code/`.
- **Thin adapters for each agent harness** (`harness/`), starting with Claude Code and installable as a plugin:

  ```bash
  /plugin marketplace add AGrupper/cyberdeck
  ```

  Other harnesses get added when they're needed.
- **Evals** (`evals/`): every piece has to show it helps, measured as runs with it vs without it. `scripts/paired.sh --runs 1` runs each case once per arm and prints Δ.

## Design basis

The workflow comes from Anthropic's own Claude Code docs and posts. Lauren Tan's pstack, Garry Tan's gstack and others are second opinions. The core idea: make one agent trustworthy through verification, take yourself out of the checking, and only then scale up and run unattended.
