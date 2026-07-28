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
just integration  # Integration tests against the real /usr/bin/caffeinate
just shim-audit   # Fail if an I/O shim has regrown decision logic
just smoke        # End-to-end: drive the built app over nodoze:// (GUI session)
just lint       # SwiftLint --strict
just fmt        # Auto-format
just fmt-check  # Format check (no changes)
just check      # the full CI gate (lint, format, shim audit, coverage, integration)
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

## The shim rule, and what the gate cannot see

Excluding the shims is only honest if they contain no decisions. That rule used to be
prose; `scripts/shim-audit.py` now holds each shim to a recorded branch budget, and
`just check` runs it. **When it fails, lift the decision into a pure, covered file —
do not raise the budget.** `BatterySnapshot.fromPowerSource` and `UpdatePlan` are
what that looks like in practice.

The gate also cannot see whether `caffeinate` does what we think. Every unit test
runs against fakes, so `just integration` runs the real binary and reads real
assertions from `pmset -g assertions`: that the argv is accepted, that `-d`/`-i` hold
what they claim, and that `-w <pid>` releases everything when the watched process is
SIGKILLed — the crash-safety promise of [ADR 0001](../docs/adr/0001-caffeinate-subprocess-with-w-selfheal.md).

`just smoke` goes one further and drives the built app itself over `nodoze://`. It is
**not** in `just check` — it needs a GUI session, and a flaky gate is worse than an
honest manual step — but run it before a release, or after touching the composition
root, URL handling, or the engine shim. It is what caught launch wiring that never
ran until the popover was first opened.

## Before submitting a PR

```bash
just check         # lint, format, shim audit, tests, 100% coverage, integration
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
├── SessionCoordinator.swift  — intent + the manual-vs-trigger ordering rules
├── SessionDisplay.swift      — session state -> menu-bar presentation + VoiceOver
├── UpdatePlan.swift          — download validation, digest check, bundle-swap command
├── UpdateSignature.swift     — is a signature required, and does this one satisfy it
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
│ ── excluded: I/O shims (branch-budgeted by scripts/shim-audit.py) ──────────────
├── CaffeinateEngine.swift    — Process(/usr/bin/caffeinate)
├── SystemServices.swift      — clock / scheduler / pid / UserDefaults
├── PowerObserver.swift       — NSWorkspace sleep-wake + IOKit power sources
├── LoginItem.swift           — SMAppService
├── Notifier.swift            — UNUserNotificationCenter
├── ReleaseChecker.swift      — URLSession (GitHub Releases)
├── SignatureFetcher.swift    — URLSession + CryptoKit Ed25519 verification
├── UpdateInstaller.swift     — download, unpack, spawn the swap (decisions in UpdatePlan)
├── HotkeyManager.swift       — Carbon RegisterEventHotKey
├── AppMonitor.swift          — NSWorkspace running applications
└── DisplayMonitor.swift      — CoreGraphics display reconfiguration
```
