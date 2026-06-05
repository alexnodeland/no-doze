# Contributing to NoDoze

## Getting started

```bash
just setup         # Install just + tools (SwiftLint, swift-format, Lefthook) and git hooks
just dev           # Build and open the app
```

`just setup` runs `brew bundle` (from the `Brewfile`) and `lefthook install`.

### Prerequisites

- macOS 26+ with Xcode Command Line Tools
- [Homebrew](https://brew.sh)

All other dependencies install via `just setup`: [just](https://github.com/casey/just),
[SwiftLint](https://github.com/realm/SwiftLint),
[swift-format](https://github.com/swiftlang/swift-format), and
[Lefthook](https://github.com/evilmartians/lefthook).

## Development

```bash
just            # List all recipes
just build      # Dev build (arm64, fast)
just release    # Release build (universal binary + ZIP)
just test       # Run unit tests
just coverage   # Tests + the hard 100% coverage gate
just lint       # SwiftLint --strict
just fmt        # Auto-format
just fmt-check  # Format check (no changes)
just check      # lint + fmt-check + coverage (the CI gate)
just clean      # Remove build artifacts
```

A thin `Makefile` mirrors these targets.

## How this project is built

NoDoze is **specification-first**. Before code, read:

1. [`docs/rfcs/0001-nodoze.md`](../docs/rfcs/0001-nodoze.md) — the RFC (ground truth).
2. [`docs/adr/`](../docs/adr/) — the 15 architecture decision records.
3. [`docs/acceptance/`](../docs/acceptance/) — Gherkin scenarios; each maps to an XCTest
   (see [`traceability.md`](../docs/acceptance/traceability.md)).

Development is **behaviour- and test-driven**: a scenario in `docs/acceptance/`
becomes a failing XCTest, then the logic file is written to make it pass.

## The 100% coverage rule

The logic layer (pure, deterministic) carries a **hard 100% region/line/function**
gate, enforced in CI by `just coverage`. The I/O shims, SwiftUI views, and `@main`
are excluded — but every *decision* must live in a pure, covered file (see
[ADR 0012](../docs/adr/0012-transition-planner-effect-plan.md) and
[ADR 0006](../docs/adr/0006-hundred-percent-coverage-gate.md)). When you add a logic
file, add it to the `LOGIC_FILES` array in `test.sh` **and** to `CoverageManifestTest`.

## Before submitting a PR

```bash
just check         # lint + format check + tests + 100% coverage gate
just fmt           # auto-fix formatting
```

Lefthook enforces format+lint on commit and the full `just check` on push.

## Architecture map

```
Sources/
├── NoDozeApp.swift          — @main, composition root, statusItem KVC, URL hand-off  (excluded)
├── TransitionPlanner.swift  — pure plan(state,event,now) -> [Effect]                 ★ in coverage
├── SessionController.swift  — applies Effects via ports; epoch dedup, clamp, confirm  (in coverage)
├── AwakeState.swift         — AwakeState / AwakeMode / MonoInstant / Effect           (in coverage)
├── CaffeinateArguments.swift— pure argv builder + AssertionFlags                      (in coverage)
├── Duration.swift           — clamp / add / cap                                       (in coverage)
├── Preset.swift             — presets <-> seconds <-> labels                          (in coverage)
├── DurationFormatter.swift  — defensive mm:ss / h:mm:ss                               (in coverage)
├── AwakeRoute.swift         — nodoze:// parse + effect                                (in coverage)
├── Settings.swift           — settings model + migration                             (in coverage)
├── LoginItemStatus.swift    — SMAppService status -> pure result                      (in coverage)
├── UpdateCheck.swift        — synchronous update decision                             (in coverage)
├── BatteryPolicy.swift      — hysteresis auto-off                                     (in coverage)
├── Ports.swift              — 9 port protocols + Effect/RouteEffect enums             (in coverage)
├── CaffeinateEngine.swift   — Process(/usr/bin/caffeinate) shim                       (excluded)
├── SystemServices.swift     — clock / scheduler / pid / UserDefaults shims            (excluded)
├── PowerObserver.swift      — NSWorkspace + IOKit shim                                (excluded)
├── LoginItem.swift          — SMAppService shim                                       (excluded)
├── ReleaseChecker.swift     — URLSession shim                                         (excluded)
├── Notifier.swift           — UNUserNotificationCenter shim                           (excluded)
├── AppViewModel.swift       — @MainActor Observable bridge                            (excluded)
├── MenuBarLabelView.swift   — cup glyph + countdown                                   (excluded)
├── PopoverView.swift        — .glassEffect presets + live countdown                   (excluded)
└── SettingsView.swift       — settings form                                          (excluded)
```
