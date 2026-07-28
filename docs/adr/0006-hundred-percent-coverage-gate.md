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

`test.sh --coverage` instruments **only the logic files listed in `logic-manifest.txt`** into `libNoDozeCore.dylib`:

```
swiftc -profile-generate -profile-coverage-mapping -enable-testing \
  -emit-library -emit-module -module-name NoDozeCore \
  -o .build-tests/libNoDozeCore.dylib  Sources/<the files in logic-manifest.txt>
```

The coverage **map** lives in the dylib, so `llvm-cov` is pointed at the dylib, never the `.xctest`. The test bundle is compiled instrumented, linked against the dylib (`-I/-L .build-tests -lNoDozeCore`, XCTest + `-lXCTestSwiftSupport`, `-Xlinker -bundle`); `test.sh` then **writes `Contents/Info.plist`** into the bundle (gotcha #1). Tests run as `LLVM_PROFILE_FILE=.build-tests/cov/nodoze-%p.profraw xcrun xctest …`.

The pipeline then **asserts ≥ 1 `.profraw` exists** (gotcha #2) before `xcrun llvm-profdata merge -sparse … -o awake.profdata` and:

```
xcrun llvm-cov export .build-tests/libNoDozeCore.dylib -instr-profile=… \
  -ignore-filename-regex='(Tests/|CaffeinateEngine\.swift|SystemServices\.swift|PowerObserver\.swift|LoginItem\.swift|ReleaseChecker\.swift|Notifier\.swift|NoDozeApp\.swift|.*View\.swift|AppViewModel\.swift)' \
  -summary-only > .build-tests/cov/cov.json
```

`scripts/coverage-gate.py cov.json` sets `THRESHOLD = 100.0` and **fails CI unless every included file is 100% region AND line AND function**. **Region is primary** — line% can read 100 while a branch is unexercised. `CoverageManifestTests` pins the exact in-coverage file list so the denominator cannot drift silently.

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
- The honest exclusion list rests on discipline — the shim-audit rule (no logic branches in shims) and `CoverageManifestTests` are the enforcement.

### Follow-ups

- `CoverageManifestTests` guards the in-coverage manifest against drift as new files land.
- Any future logic must keep its decisions in pure files so the gate stays meaningful; new branches in a shim are a signal to lift logic into the planner.
- v2 surfaces (global hotkey, triggers) are explicitly out of the gate and must route their decisions through pure, in-coverage code to qualify.

## Amendment (2026-07-28) — the manifest pin is now real, and stronger

The `CoverageManifestTests` this ADR relies on for its central honesty claim was
never written; the exclusion list rested entirely on discipline, and the manifest
existed in three hand-synchronised copies (`test.sh`, `coverage-gate.py`, the docs).

It now exists, and the manifest has one home:

- **[`logic-manifest.txt`](../../logic-manifest.txt)** is the single source of truth,
  read by `test.sh` (what to compile) and `scripts/coverage-gate.py` (what must appear
  in the report).
- **`Tests/CoverageManifestTests.swift`** pins its own copy of the list against the
  manifest that `test.sh` actually compiled, passed through the environment — so
  editing the manifest without acknowledging it fails the suite.
- Crucially, it also asserts that **every** file in `Sources/` is either in the
  manifest or in a `declaredExclusions` entry **with a stated reason**. This closes the
  hole neither the old design nor the coverage report could see: a *new* logic file
  that nobody adds to the manifest is never compiled into the dylib, never measured,
  and — before this — never complained about.

## Amendment (2026-07-28, part 2) — the two things the gate structurally cannot see

The pin above makes the *denominator* honest. Two gaps remained that no coverage
number could ever close, so both are now separate, enforced checks in `just check`:

**1. The excluded side had no enforcement at all.** This ADR's honesty argument rests
on "the shims are zero-branch effect interpreters", and nothing measured that.
`PowerObserver.snapshot()` had drifted into doing real arithmetic — a divide-by-zero
guard and an unclamped percentage — which is precisely the kind of decision the
argument claims does not live there. `scripts/shim-audit.py` now holds every shim to
a recorded branch budget and fails CI when one grows. The remedy is to lift the
decision (`BatterySnapshot.fromPowerSource`, `UpdatePlan`, `Hotkey.mask`), not to
raise the budget.

**2. Nothing ever ran `caffeinate`.** 100% of the planner's *intent* was proven and
0% of its *effect*: no test checked that the argv is accepted, that the assertions
are actually held, or that `-w <pid>` releases them — the crash-safety promise of
ADR 0001, and the single most consequential claim NoDoze makes.
`scripts/integration-test.sh` runs the real binary and reads real assertions out of
`pmset -g assertions`, scoped by pid so other processes cannot affect the result.
It takes about four seconds and always kills what it spawns.

A third change is a consequence rather than a check: the session *intent* layer
(manual-vs-trigger ordering) moved out of `AppViewModel` and into the covered
`SessionCoordinator`. It had been on the excluded side, and its two ordering rules
were the subtlest logic in the app.
