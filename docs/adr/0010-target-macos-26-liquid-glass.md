# ADR 0010 — Target macOS 26 with Liquid Glass SwiftUI

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0004](0004-pure-swiftc-build.md), [ADR 0006](0006-hundred-percent-coverage-gate.md), [ADR 0007](0007-menubarextra-window-plus-nsmenu.md)

## Context

NoDoze's UI is a `MenuBarExtra(.window)` popover that renders a live `TimelineView(.periodic)` countdown ([ADR 0007](0007-menubarextra-window-plus-nsmenu.md)). The visual identity we want is Apple's Liquid Glass material, applied to the popover via the SwiftUI `.glassEffect` modifier. `.glassEffect` is a macOS 26 API; it does not exist on earlier systems and has no first-party back-deployment.

Three forces converge on a single floor:

- **Look.** The popover's distinctive appearance depends on `.glassEffect`. Supporting an older OS means a branched fallback view and a second, lesser visual path to design, test, and maintain.
- **CI.** The pipeline runs a single `check` job on the `macos-26` GitHub runner ([RFC 0001 §9](../rfcs/0001-nodoze.md)). Choosing 26.0 makes the deployment target and the CI toolchain identical — no SDK or runner mismatch.
- **Coverage.** The 100% gate ([ADR 0006](0006-hundred-percent-coverage-gate.md)) instruments only the logic files into `libNoDozeCore.dylib` and points `llvm-cov` at that dylib. Building it thin **arm64** keeps the coverage path single-architecture, avoiding `-arch` juggling and per-slice profile merging that a lower floor with universal test binaries would force.

The cost is reach: macOS 26 is the current major release, so a 26.0 floor excludes every Mac that has not upgraded. This reach-vs-polish trade-off was raised explicitly in the design and **signed off by the owner** ([RFC 0001 §11](../rfcs/0001-nodoze.md), risk: "Liquid Glass narrows reach (macOS 26 only) — accepted trade-off").

## Decision

NoDoze targets **macOS 26.0** as its minimum.

- `Info.plist` sets `LSMinimumSystemVersion` to `26.0`.
- Every `swiftc` invocation — dev build, coverage build, and the test bundle — compiles with `-target arm64-apple-macosx26.0`. The instrumented `libNoDozeCore.dylib` and the `.xctest` bundle both use this triple, so the coverage path stays thin arm64 ([ADR 0006](0006-hundred-percent-coverage-gate.md)).
- The release build adds `-target x86_64-apple-macosx26.0` and `lipo`s the two slices into the universal `NoDoze.app` shipped as `NoDoze-universal.zip` ([ADR 0004](0004-pure-swiftc-build.md), [ADR 0011](0011-distribution-homebrew-cask.md)). The x86_64 slice exists only for distribution; it is never built into the coverage dylib.
- `PopoverView.swift` applies `.glassEffect` directly, with no availability check and no fallback path. This file is excluded from the coverage gate (it is a SwiftUI view body).

## Alternatives considered

- **Floor at macOS 15 or 14.** Wider reach, but `.glassEffect` is unavailable, so the popover loses its Liquid Glass identity and needs a branched fallback view. A pre-26 floor also diverges from the `macos-26` CI runner's SDK. Rejected: the polish loss and the branched UI are not worth the reach at v1.
- **Floor at 26.0 but back-deploy with a custom material fallback.** Keeps reach while guarding `.glassEffect` behind `if #available`. Rejected: introduces an untested second visual path and `@available` branching in a view layer that is already excluded from coverage, adding maintenance burden for users on an OS we have chosen not to prioritize.
- **Universal (arm64 + x86_64) coverage build.** Run the gate against a fat test binary for parity with the shipped app. Rejected: it forces `-arch` juggling and per-slice `.profraw` merging into the `llvm-cov` path for zero coverage benefit; the logic is architecture-independent, so a thin arm64 dylib measures it exactly.

## Consequences

### Positive

- The popover ships true Liquid Glass via `.glassEffect` with no fallback code.
- Deployment target equals the CI toolchain (`macos-26`), eliminating SDK/runner skew.
- The coverage dylib stays thin arm64, keeping the `llvm-cov` pipeline single-architecture and simple ([ADR 0006](0006-hundred-percent-coverage-gate.md)).
- Releases remain universal (arm64 + x86_64) for Intel and Apple Silicon users on macOS 26.

### Negative / trade-offs

- Every Mac not yet on macOS 26 is excluded at v1 — a deliberate, owner-signed-off reach cost.
- The app is coupled to a current-major API surface; a future `.glassEffect` change must be tracked against the single supported floor.
- Intel coverage is asserted only by the release `lipo`, not by the gate, since the gate measures the thin arm64 dylib (acceptable: the logic layer is architecture-independent).

### Follow-ups

- A lower floor with a Liquid-Glass-or-fallback view is a possible v2 reach expansion if demand warrants; deferred until hotkey and triggers land ([ADR 0015](0015-honest-caffeinated-parity-framing.md)).
- The docs site and README state the macOS 26 requirement alongside the Homebrew cask install ([ADR 0011](0011-distribution-homebrew-cask.md)).
