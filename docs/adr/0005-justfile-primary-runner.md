# ADR 0005 — `justfile` is the primary command runner (thin `Makefile` mirror)

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md); [ADR 0004](0004-pure-swiftc-build.md); [ADR 0006](0006-hundred-percent-coverage-gate.md)

## Context

NoDoze mirrors the **StatusBar** reference standard — a pure `swiftc` build with no SPM and no Xcode project ([ADR 0004](0004-pure-swiftc-build.md)) — but its workflow is heavier than StatusBar's: the test path is a multi-step `swiftc` → `xctest` → `llvm-profdata` → `llvm-cov` → gate pipeline ([ADR 0006](0006-hundred-percent-coverage-gate.md)), and `coverage` must chain a script with a Python gate inside a single `set -euo pipefail` shell body. StatusBar drives everything from a `Makefile`. A `Makefile` handles `name: command` recipes well but is awkward for multi-line shell recipes, conditional arguments (e.g. an optional `--version`), and recipe-to-recipe dependencies; tab-vs-space sensitivity and implicit `.PHONY` upkeep add friction. The same recipe names are invoked from three places — a developer's shell, the `lefthook` git hooks, and CI — so the runner must be reproducible, self-documenting, and trivially installable on a fresh `macos-26` runner. This is a deliberate delta from StatusBar, which uses a `Makefile` only.

## Decision

NoDoze uses a **`justfile` as the primary command runner**; a thin `Makefile` mirror is retained for muscle memory and delegates to the underlying scripts. The `justfile` exposes these recipes: `default` (lists recipes via `just --list`), `build`, `release` (optional `ver=''` → conditional `--version`), `test`, `lint` (`swiftlint lint --strict`), `fmt` (`swift-format format --in-place --recursive`), `fmt-check` (`swift-format lint --strict --recursive`), `check` (depends on `lint fmt-check test coverage`), `dev` (build then `open ./build/NoDoze.app`), `install` (`cp -R` into `/Applications`), `clean`, and `setup` (`brew install just` if missing, `brew bundle`, `lefthook install`). The `coverage` recipe is a multi-line `#!/usr/bin/env bash` / `set -euo pipefail` body that runs `./test.sh --coverage` then `python3 scripts/coverage-gate.py .build-tests/cov/cov.json`. The `Brewfile` adds `just` alongside `swiftlint`, `swift-format`, and `lefthook`. `lefthook.yml` calls `just` directly: pre-commit runs `just fmt` (stage_fixed) + `just lint`; pre-push runs `just check`, so the hard 100% gate runs locally before a push. CI (`ci.yml`, single `check` job on `macos-26`) installs the runner via `extractions/setup-just@v4` (pinned `just-version: 1.46.0`), then runs `just lint`, `just fmt-check`, `just coverage`, and `just build`.

## Alternatives considered

- **`Makefile` only (the StatusBar approach).** Rejected as the primary runner: poor ergonomics for the multi-line `coverage` body and the conditional `release` argument, tab-sensitivity, and manual `.PHONY` bookkeeping. Kept as a thin mirror so existing `make build`/`make test` muscle memory still works.
- **Raw shell scripts with no runner.** Rejected: no unified `--list` discoverability, no recipe dependencies (`check` fanning out to four recipes), and each call site would duplicate argument wiring.
- **`npm`/`package.json` scripts or a `Taskfile`.** Rejected: pulls a foreign toolchain (Node) or a less-standard runner into an otherwise dependency-light Swift project; `just` is a single Homebrew-installable binary with a first-party GitHub Action.

## Consequences

### Positive

- One self-documenting runner (`just --list`) is the single source of commands for developers, `lefthook`, and CI — no drift between hooks and the pipeline.
- Multi-line recipes (`coverage`) and conditional arguments (`release ver=''`) are first-class, so the coverage gate and versioned release stay readable.
- `extractions/setup-just` plus a pinned version makes CI provisioning a single step; the `Brewfile` and `just setup` make local onboarding one command.

### Negative / trade-offs

- A new tool dependency (`just`) beyond StatusBar's zero-extra-runner baseline; contributors must install it (mitigated by `just setup` / `Brewfile` / `extractions/setup-just`).
- Two entry points (`justfile` + mirror `Makefile`) must be kept in sync, a small maintenance cost accepted in exchange for muscle-memory compatibility.
- A deliberate divergence from the StatusBar reference, so the two projects' runner conventions are no longer identical.

### Follow-ups

- The `Makefile` mirror only needs to cover the common verbs (`build`, `test`, `check`); it delegates to `build.sh`/`test.sh` rather than reimplementing recipe logic.
- A future per-recipe smoke check (or a CI step asserting `just --list` parses) could guard against `justfile`/`Makefile` drift.
- v2 hotkey/trigger work and any new scripts attach as additional `just` recipes, keeping all call sites (hooks, CI) unchanged.
