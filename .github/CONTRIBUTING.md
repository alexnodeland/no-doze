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
2. [`docs/adr/`](../docs/adr/) — the architecture decision records (0001–0018).
3. [`docs/acceptance/`](../docs/acceptance/) — Gherkin scenarios; each maps to an XCTest
   (see [`traceability.md`](../docs/acceptance/traceability.md)).

Development is **behaviour- and test-driven**: a scenario in `docs/acceptance/`
becomes a failing XCTest, then the logic file is written to make it pass.

## The 100% coverage rule

The logic layer (pure, deterministic) carries a **hard 100% region/line/function**
gate, enforced in CI by `just coverage`. The I/O shims, SwiftUI views, and `@main`
are excluded — but every *decision* must live in a pure, covered file (see
[ADR 0012](../docs/adr/0012-transition-planner-effect-plan.md) and
[ADR 0006](../docs/adr/0006-hundred-percent-coverage-gate.md)).

[`logic-manifest.txt`](../logic-manifest.txt) is the single source of truth for which
files are in coverage; `test.sh`, `scripts/coverage-gate.py`, and
`Tests/CoverageManifestTests.swift` all read it. When you add a file to `Sources/`,
`CoverageManifestTests` fails until you either add it to the manifest or record it in
that test's `declaredExclusions` with the reason it cannot be pure — so a new file
can never go silently unmeasured.

## Before submitting a PR

```bash
just check         # lint + format check + tests + 100% coverage gate
just fmt           # auto-fix formatting
```

Lefthook enforces format+lint on commit and the full `just check` on push.

## Architecture map

The authoritative split is [`logic-manifest.txt`](../logic-manifest.txt) plus the
`declaredExclusions` map in `Tests/CoverageManifestTests.swift`. In summary:

```
Sources/
│ ── in coverage (pure; Foundation only; hard 100% gate) ────────────────────────
├── TransitionPlanner.swift   — plan(state, event, context) -> Plan            ★ the heart
├── SessionController.swift   — applies Effects via ports; epoch keys, hysteresis
├── AwakeState.swift          — AwakeState / AwakeMode / MonoInstant / Event / Effect
├── Ports.swift               — the port protocols + shared value types
├── CaffeinateArguments.swift — argv builder + AssertionFlags
├── Duration.swift            — the one clamp/cap/add boundary
├── DurationFormatter.swift   — defensive mm:ss, pill, and spoken labels
├── AwakeRoute.swift          — nodoze:// parse + effect
├── Settings.swift            — settings model + migration
├── LoginItemStatus.swift     — SMAppService status -> meaning, + revert-on-failure
├── UpdateCheck.swift         — version compare + update decision
├── UpdateSchedule.swift      — is an automatic check due?
├── BatteryPolicy.swift       — low-battery auto-off with hysteresis
├── TriggerPolicy.swift       — do the current conditions demand awake?
├── TriggerCoordinator.swift  — manual-vs-trigger conflict resolution
├── Hotkey.swift              — hotkey value + display string
│ ── excluded: composition root and SwiftUI views ────────────────────────────────
├── NoDozeApp.swift           — @main, wiring, statusItem KVC, URL hand-off
├── AppViewModel.swift        — @MainActor ObservableObject bridge
├── PopoverView.swift         — menu-bar popover
├── SettingsView.swift        — settings form
├── MenuBarLabelView.swift    — cup glyph + countdown
│ ── excluded: zero-branch I/O shims ─────────────────────────────────────────────
├── CaffeinateEngine.swift    — Process(/usr/bin/caffeinate)
├── SystemServices.swift      — clock / scheduler / pid / UserDefaults
├── PowerObserver.swift       — NSWorkspace sleep-wake + IOKit power sources
├── LoginItem.swift           — SMAppService
├── Notifier.swift            — UNUserNotificationCenter
├── ReleaseChecker.swift      — URLSession (GitHub Releases)
├── UpdateInstaller.swift     — download, unpack, swap, relaunch
├── HotkeyManager.swift       — Carbon RegisterEventHotKey
├── AppMonitor.swift          — NSWorkspace running applications
└── DisplayMonitor.swift      — CoreGraphics display reconfiguration
```
