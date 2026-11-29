# cyberdeck

My own workflow kit for building software with coding agents: a lot of output, at very high quality.

**Status:** empty. The plan comes next, in `PLAN.md`.

## What it will be

- **A harness-neutral core** (`core/`): skills (`SKILL.md`), agents, principles and per-repo templates.
- **Thin adapters for each agent harness** (`harness/`), starting with Claude Code and installable as a plugin:

  ```bash
  /plugin marketplace add AGrupper/cyberdeck
  ```

  Other harnesses get added when they're needed.
- **Evals** (`evals/`): every piece has to show it helps, measured as runs with it vs without it.

## Design basis

The workflow comes from Anthropic's own Claude Code docs and posts. Lauren Tan's pstack, Garry Tan's gstack and others are second opinions. The core idea: make one agent trustworthy through verification, take yourself out of the checking, and only then scale up and run unattended.
