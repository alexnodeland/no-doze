# ADR 0004 — Pure `swiftc` build — no SPM, no Xcode project

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0006](0006-hundred-percent-coverage-gate.md), [ADR 0005](0005-justfile-primary-runner.md)

## Context

NoDoze mirrors the **StatusBar** reference standard, which builds with `swiftc` directly — no Swift Package Manager manifest, no `.xcodeproj`. We adopt the same standard because the project is small and self-contained: a single SwiftUI menu-bar app whose entire dependency set is system frameworks (`AppKit`, `SwiftUI`, `Foundation`, `ServiceManagement`, `UserNotifications`, `IOKit`). There is no third-party dependency to resolve, so a package manager buys nothing and costs an opaque layer between source and binary.

The hard 100% coverage gate ([ADR 0006](0006-hundred-percent-coverage-gate.md)) is the decisive constraint. The gate instruments **only** the logic files listed in `logic-manifest.txt` into `libNoDozeCore.dylib` and points `llvm-cov` at that dylib, while the release app compiles **all** `Sources/*.swift`. This split — two different file sets, one shared source tree, with `swiftc` flags differing per build — is trivial to express as direct compiler invocations and awkward to express through SPM targets or an Xcode scheme. Direct control over the exact `swiftc` argv is therefore a requirement, not a preference.

## Decision

NoDoze builds with pure `swiftc`. There is no `Package.swift` and no Xcode project.

- **`build.sh`** compiles all of `Sources/*.swift` as **one compilation unit** into `NoDoze.app`. Dev builds target arm64; `--release` produces a universal binary by `lipo`-ing arm64 + x86_64 slices, and `--version` stamps the bundle. The release build uses `-O` with **no coverage flags**, so every source file — logic, io-shims, views, `@main` — is compiled exactly as it ships.
- **`test.sh`** compiles `Tests/*.swift` + `Tests/Fakes/*.swift` into an **XCTest bundle** (`AwakeTests.xctest`) via `swiftc -Xlinker -bundle`, linking `libNoDozeCore.dylib`. Because a `swiftc`-built bundle has no `Info.plist`, `test.sh` writes `Contents/Info.plist` itself, then runs the bundle with **`xcrun xctest .build-tests/AwakeTests.xctest`**.
- Both scripts pass `-target arm64-apple-macosx26.0` and `-sdk "$(xcrun --show-sdk-path)"`. The `justfile` is the primary runner over these scripts ([ADR 0005](0005-justfile-primary-runner.md)).

**SourceKit cross-file false positives are expected and accepted.** Editors that rely on SourceKit without an SPM/Xcode build graph will flag "cannot find symbol" across files, because the symbols only resolve when the whole `Sources/` set is compiled as one unit. These diagnostics are editor-only; `build.sh` and `test.sh` are the source of truth for whether the code compiles.

## Alternatives considered

- **Swift Package Manager (`Package.swift`).** Rejected: adds a manifest and resolution layer with no dependencies to resolve, diverges from the StatusBar standard, and obscures the per-file-set instrumentation the coverage gate needs. SPM's library/test-target model does not cleanly express "instrument these 14 files into a dylib, compile all files for release."
- **Xcode project (`.xcodeproj`).** Rejected: opaque, non-diffable build settings, a GUI-centric workflow at odds with the `justfile`/CI-first toolchain, and a heavier dependency on the IDE than the `swiftc` + `xcrun` toolchain the `macos-26` runner already ships.
- **Resolve SourceKit cross-file errors by adopting a build graph.** Rejected: it would reintroduce SPM/Xcode solely for editor comfort. The false positives are cosmetic and the build scripts authoritatively validate compilation.

## Consequences

### Positive

- Exact, readable control over every `swiftc` flag, which is what makes the dual-build coverage strategy ([ADR 0006](0006-hundred-percent-coverage-gate.md)) expressible at all.
- Matches the StatusBar reference standard, keeping tooling, CI, and contributor expectations aligned.
- Zero dependency-resolution surface; the `macos-26` runner's Xcode toolchain provides `swiftc`, `xcrun xctest`, `llvm-cov`, and `llvm-profdata` with no extra setup.
- Fast, transparent builds — source maps directly to compiler invocation with nothing generated in between.

### Negative / trade-offs

- **SourceKit cross-file false positives** in editors without a build graph; contributors must rely on `just build` / `just test` rather than live editor diagnostics.
- No IDE-managed incremental build graph; `build.sh` recompiles the unit rather than tracking fine-grained dependencies.
- The XCTest pipeline is hand-rolled (linker flags, rpaths, the manually written `Info.plist`), so it carries more bespoke shell than an Xcode test scheme would.
- If a true third-party dependency is ever required, this decision must be revisited, since vendoring or adopting SPM would then be on the table.

### Follow-ups

- The XCTest bundle produced here is the substrate for the coverage gate ([ADR 0006](0006-hundred-percent-coverage-gate.md)); the `Info.plist` write and the `.profraw`-exists assertion live in that pipeline.
- A short `CONTRIBUTING` note documenting the SourceKit false positives and the build-script-as-source-of-truth rule.
- The `justfile` recipes (`build`, `release`, `test`, `coverage`) and the thin `Makefile` mirror wrap these scripts ([ADR 0005](0005-justfile-primary-runner.md)).
