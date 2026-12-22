# cyberdeck

My own workflow kit for building software with coding agents: a lot of output, at very high quality.

**Status:** 0.5.0. Hand over a task in plain words. Claude says back what it understood, waits for a yes, builds only that, tests it itself and comes back with a PR written for someone who doesn't read code. The owner keeps merge and going live. `PLAN.md` is the current plan, and the release history is in [`CHANGELOG.md`](CHANGELOG.md).

## Use it

```bash
/plugin marketplace add AGrupper/cyberdeck
/plugin install cyberdeck@cyberdeck
```

In cloud sessions the plugin comes from your claude.ai account, so add it there once. cyberdeck brings the steps and tools every project shares. A project's own commands, checks, keys and hosting stay in that project's repo.

Then, inside the repo you want to work in:

| Command | What it does |
|---|---|
| `/cyberdeck:setup` | Writes the kit into the repo: `CLAUDE.md` sections (the request loop and the owner's part), `REVIEW.md` (the review rules), permissions and sandbox, the hooks (protected paths, format, Stop check, proof line, push guard), a PR template, and an escaped-bugs log. Then it builds the project's own check, sees each row fail once, and writes how the project is checked, which keys it needs and how it goes live, all in that repo. Rerun it to update the kit. Add `github` for the checks and review on every PR, or `release` for automatic release tags. |
| `/cyberdeck:brief <ask>` | Sizes an ask against the repo's risk tiers, and writes a brief with a done check that can fail. |
| `/cyberdeck:learn <what went wrong>` | Turns a repeated correction into the strongest check that works. `weekly` prunes the checks. |

The rules they all follow are in [`core/workflow.md`](core/workflow.md).

## What it will be

- **A harness-neutral core** (`core/`): the workflow rules and the skills, as plain markdown in the open `SKILL.md` format. Claude Code formats such as hooks and settings live in `harness/claude-code/`.
- **Thin adapters for each agent harness** (`harness/`), starting with Claude Code and installable as a plugin:

  ```bash
  /plugin marketplace add AGrupper/cyberdeck
  ```

  Other harnesses get added when they're needed.
- **Evals** (`evals/`): every piece has to show it helps, measured as runs with it vs without it. `scripts/paired.sh --runs 1` runs each case once per arm and prints Δ.

## Design basis

The workflow comes from Anthropic's own Claude Code docs and posts. Lauren Tan's pstack, Garry Tan's gstack and others are second opinions. The core idea: make one agent trustworthy through verification, take yourself out of the checking, and only then scale up and run unattended.
