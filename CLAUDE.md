# NoDoze — Claude Code Context

NoDoze is a macOS menu-bar app that wraps `/usr/bin/caffeinate` to keep a Mac
awake for a preset duration or indefinitely. Ground truth lives in
[`docs/rfcs/0001-nodoze.md`](docs/rfcs/0001-nodoze.md) and the ADRs under
[`docs/adr/`](docs/adr/). Behaviour is specified as Gherkin in
[`docs/acceptance/`](docs/acceptance/), each scenario mapping 1:1 to an XCTest.

## Build & Test (primary runner is `just`)

```bash
just setup          # One-time: install just + tools + git hooks
just build          # Dev build (arm64) → build/NoDoze.app
just test           # Run unit tests
just coverage       # Tests + HARD 100% coverage gate on the logic layer
just lint           # SwiftLint --strict
just fmt            # swift-format in place
just fmt-check      # Format check (CI)
just check          # lint + fmt + shim-audit + coverage + integration (the CI gate)
just integration    # Run the real /usr/bin/caffeinate and read real assertions
just smoke          # Launch the built app and drive it over nodoze:// (GUI session)
just shim-audit     # Fail if an I/O shim has regrown decision logic
just dev            # Build and open the app
just clean          # Remove build artifacts
```

A thin `Makefile` mirrors these (ADR 0005).

## Architecture (hexagonal core + pure planner)

- **Pure `swiftc` build** — no SPM, no Xcode project. The release app compiles
  all `Sources/*.swift` as one module via `build.sh`. (ADR 0004)
- **Logic core (100%-covered):** pure value types + deterministic functions. The
  heart is `TransitionPlanner.plan(state, event, nowMono) -> [Effect]` (ADR 0012);
  `SessionController` is a thin applier that hands `Effect`s to **ports** (protocols);
  `SessionCoordinator` sits above it and owns intent — when to touch the controller,
  and how manual control and automatic triggers resolve against each other.
- **`AppViewModel` holds no decisions.** It mirrors `SessionCoordinator` into
  `@Published` properties. If you find yourself writing an `if` there, the decision
  belongs in the coordinator, `SessionDisplay`, or a policy type.
- **Ports (9):** `SleepPreventing`, `MonotonicClock`, `Scheduler`, `PIDProviding`,
  `LoginItemControlling`, `ReleaseChecking`, `SystemPowerObserving`, `KeyValueStore`,
  `Notifying`. Real impls are thin **shims** (excluded from coverage); tests use **fakes**.
- **Timing:** monotonic (`mach_continuous_time`) is authoritative for remaining
  time (survives sleep; immune to clock jumps); wall-clock `Date` is display-only;
  reconcile + respawn on `.didWake`. (ADR 0002)
- **Engine:** spawn `/usr/bin/caffeinate` with `<flags> [-t N] -w <livePID>`. The
  `-w` self-heals an orphaned assertion if NoDoze dies. (ADR 0001)
- **Epochs are monotonic across idle gaps** — the high-water mark lives on the
  controller and reaches the planner as `PlanContext.lastEpoch`, so a late callback
  from a finished session can never alias a live one.
- **Launch wiring lives in `applicationDidFinishLaunching`, never `.onAppear`.**
  `MenuBarExtra` content is built lazily, so `.onAppear` does not fire until the
  popover is first opened — which silently disabled the URL scheme, the hotkey, the
  trigger monitors, restore-last-session, and update checks. See `AppComposition`.

## The coverage boundary (read before adding a file)

A file is **in coverage** iff it makes ZERO direct calls to `Process` /
`SMAppService` / `URLSession` / `UN*` / IOKit / `NSWorkspace` / `Timer` / `Date()` /
`UserDefaults` and contains ZERO SwiftUI/AppKit view bodies.

[`logic-manifest.txt`](logic-manifest.txt) is the **single source of truth** for
that list. It is read by `test.sh` (what to compile into the coverage dylib), by
`scripts/coverage-gate.py` (which files must appear in the report), and by
`Tests/CoverageManifestTests.swift`, which pins its own copy against it AND asserts
that **every** file in `Sources/` is either in the manifest or in an explicit
`declaredExclusions` entry with a stated reason. So: adding a Swift file to
`Sources/` fails the suite until you classify it. If you add a shim, keep it
**zero-branch** (any branch with logic must be lifted into a tested pure function —
see `LoginItemStatus.resolve`).

## Key gotchas

- **Two compilations of logic files.** The release build compiles them as part of
  the app module; `test.sh` compiles ONLY the manifest's files into `libNoDozeCore.dylib`
  (with `-enable-testing`) and the tests `@testable import NoDozeCore`. Logic files
  must therefore not reference any shim/view type.
- **`.xctest` needs an `Info.plist`.** A `swiftc`-built bundle has none; `test.sh`
  writes it, or `xcrun xctest` fails with "executable couldn't be located".
- **Coverage is measured against the dylib**, not the `.xctest` bundle.
- **REGION coverage is primary** in the gate — line% can read 100% with a branch
  unexercised.
- **SourceKit false positives** — "Cannot find X in scope" across files is expected
  (no SPM package); only `just build` / `just test` matter.

## Coding conventions

- 4-space indentation, 140-char lines (`.swift-format`); SwiftLint `--strict`.
- Logic files import only `Foundation`. Keep SwiftUI/AppKit out of the core.
- `@AppStorage`/`UserDefaults` only behind the `KeyValueStore` port.
