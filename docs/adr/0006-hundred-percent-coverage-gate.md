# ADR 0006 — Hard 100% coverage gate on the logic layer via `llvm-cov`

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0004](0004-pure-swiftc-build.md), [ADR 0005](0005-justfile-primary-runner.md), [ADR 0012](0012-transition-planner-effect-plan.md)

## Context

NoDoze manages a `caffeinate` subprocess whose failure modes are silent and dangerous: an orphaned assertion keeps a Mac awake forever, a drifted timer lies about remaining time, and a failed spawn can show "awake" over a sleeping machine. Goal **G5** demands these behaviours be proven, not asserted.

A pure `swiftc` build ([ADR 0004](0004-pure-swiftc-build.md)) has no SPM/Xcode coverage harness to lean on, so the pipeline is hand-built. The architecture makes a hard gate tractable: every risky decision — spawn ordering, the spawn-before-kill handoff, callback de-duplication, start-failure handling, sleep/wake reconciliation — is lifted out of the I/O shims and into the pure `TransitionPlanner` ([ADR 0012](0012-transition-planner-effect-plan.md)). The shims are reduced to zero-branch effect interpreters. This is what makes "100%" honest rather than a vanity metric.

Two empirically-reproduced gotchas shape the pipeline: a `swiftc`-built `.xctest` bundle has **no `Info.plist`**, so `xcrun xctest` fails with a misleading "executable couldn't be located"; and a silent test-run failure can leave a stale `cov.json` reading 100%, so the gate must verify a `.profraw` was actually produced.

## Decision

`test.sh --coverage` instruments **only the 14 logic files** into `libNoDozeCore.dylib`:

```
swiftc -profile-generate -profile-coverage-mapping -enable-testing \
  -emit-library -emit-module -module-name NoDozeCore \
  -o .build-tests/libNoDozeCore.dylib  Sources/<14 logic files>
```

The coverage **map** lives in the dylib, so `llvm-cov` is pointed at the dylib, never the `.xctest`. The test bundle is compiled instrumented, linked against the dylib (`-I/-L .build-tests -lNoDozeCore`, XCTest + `-lXCTestSwiftSupport`, `-Xlinker -bundle`); `test.sh` then **writes `Contents/Info.plist`** into the bundle (gotcha #1). Tests run as `LLVM_PROFILE_FILE=.build-tests/cov/nodoze-%p.profraw xcrun xctest …`.

The pipeline then **asserts ≥ 1 `.profraw` exists** (gotcha #2) before `xcrun llvm-profdata merge -sparse … -o awake.profdata` and:

```
xcrun llvm-cov export .build-tests/libNoDozeCore.dylib -instr-profile=… \
  -ignore-filename-regex='(Tests/|CaffeinateEngine\.swift|SystemServices\.swift|PowerObserver\.swift|LoginItem\.swift|ReleaseChecker\.swift|Notifier\.swift|NoDozeApp\.swift|.*View\.swift|AppViewModel\.swift)' \
  -summary-only > .build-tests/cov/cov.json
```

`scripts/coverage-gate.py cov.json` sets `THRESHOLD = 100.0` and **fails CI unless every included file is 100% region AND line AND function**. **Region is primary** — line% can read 100 while a branch is unexercised. A `CoverageManifestTest` pins the exact in-coverage file list so the denominator cannot drift silently.

## Alternatives considered

- **A relaxed threshold (e.g. 90%).** Rejected: it permits exactly the untested risky branches NoDoze exists to eliminate; 100% on a deliberately-narrow, pure layer is achievable and meaningful.
- **Whole-app coverage including shims and views.** Rejected: there is no headless event loop for SwiftUI/AppKit under `xcrun xctest`, and the shims perform real or environment-mutating syscalls (spawning `caffeinate` would keep the CI runner awake; `SMAppService` mutates login state; `URLSession` hits the network).
- **Line/function coverage only.** Rejected: line% hides unexercised branches; region coverage is the only metric that catches them.
- **Pointing `llvm-cov` at the `.xctest`.** Rejected: the coverage map lives in the dylib, so this yields no data.
- **`xcodebuild`/`xccov`.** Rejected: it reintroduces the Xcode project deliberately avoided in [ADR 0004](0004-pure-swiftc-build.md).

## Consequences

### Positive

- Every logic branch — including all spawn ordering, handoff, dedup, start-failure, and reconciliation decisions in the planner — is provably exercised.
- The gate runs as a few `llvm-cov` lines on the existing test path; `just coverage` invokes it locally and in CI, no separate job ([ADR 0005](0005-justfile-primary-runner.md)).
- Both silent-failure traps (missing `Info.plist`, stale `cov.json`) are caught explicitly.

### Negative / trade-offs

- 100% is a hard wall: a new logic branch blocks merge until a region-covering test exists.
- The hand-built `swiftc` + `llvm-cov` pipeline is bespoke and must track toolchain changes.
- The honest exclusion list rests on discipline — the shim-audit rule (no logic branches in shims) and `CoverageManifestTest` are the enforcement.

### Follow-ups

- `CoverageManifestTest` guards the in-coverage manifest against drift as new files land.
- Any future logic must keep its decisions in pure files so the gate stays meaningful; new branches in a shim are a signal to lift logic into the planner.
- v2 surfaces (global hotkey, triggers) are explicitly out of the gate and must route their decisions through pure, in-coverage code to qualify.
