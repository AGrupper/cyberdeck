# Changelog

This file lists every notable change to cyberdeck.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- The plugin manifest `.claude-plugin/plugin.json` and the marketplace `.claude-plugin/marketplace.json`, with the plugin at the repo root.
- Stub skills `brief`, `make-verify`, `learn`, and `setup`. PLAN.md §2 builds them.
- `scripts/check.sh`, which runs strict manifest validation, a privacy scan, a `core/` neutrality check, a skill name clash check, and a local install check.
- A CI workflow that runs `scripts/check.sh` on every pull request and on every push to `main`.
- The MIT license.
