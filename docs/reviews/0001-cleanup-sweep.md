# Review 0001 — Full-repo sweep (v0.3.1)

- **Date:** 2026-07-28
- **Scope:** every file in the repository — logic, shims, views, build, CI, docs
- **Baseline:** `main` @ `4c65f12`, 168 tests, 16 logic files at 100% region/line/function

## The short version

This is a genuinely well-built small app. The hexagonal split is real, not
decorative: `TransitionPlanner` holds every ordering, dedup, and reconciliation
decision as a pure function, and the shims really are thin. The spec-first trail
(RFC → ADRs → Gherkin → tests) is unusually complete for a project this size, and
the monotonic-clock and `-w <pid>` decisions are the right ones for the domain.

The problems are not architectural. They are the specific ways a **spec-first,
100%-covered** project decays: the code moves and the specification does not, and
the number stays green the whole time because the number cannot see what it is not
measuring. Every finding below is a version of that.

The most important single finding is **F1**: the test that the RFC, three ADRs,
`CLAUDE.md`, `CONTRIBUTING.md`, and `test.sh` all cite as the reason the 100% is
trustworthy did not exist.

---

## A. The coverage boundary

### F1 — `CoverageManifestTest` was cited six times and never written · **fixed**

`docs/rfcs/0001-nodoze.md`, ADR 0003, ADR 0006, ADR 0012, `CLAUDE.md`, and a
comment in `test.sh` all name `CoverageManifestTest` as the mechanism that stops
the coverage denominator drifting. ADR 0006 leans on it hardest: *"the honest
exclusion list rests on discipline — the shim-audit rule and `CoverageManifestTest`
are the enforcement."*

There was no such test. `test.sh` even pointed at a file — `Tests/PortsFakesTests.swift`
— that does not exist in the repository.

This matters more than a missing test usually would, because of *which* failure it
was supposed to catch. `coverage-gate.py`'s `REQUIRED_FILES` set did catch a file
being *removed* from the manifest. Nothing at all caught a file being **added to
`Sources/` and never put in the manifest**: it is not compiled into the dylib, so it
produces no coverage regions, so it cannot appear in the report, so it cannot fail
the gate. A new logic file could ship with zero tests and CI would print a green
"all 16 logic files at 100%".

**Fixed.** `Tests/CoverageManifestTests.swift` now exists and enumerates `Sources/`,
asserting an exact partition: every file is either in the manifest or in a
`declaredExclusions` entry **with a stated reason**. Verified by adding a throwaway
`Sources/ZZScratchLogic.swift` — the suite fails with the file named.

### F2 — The manifest lived in three hand-synchronised copies · **fixed**

`test.sh`'s `LOGIC_FILES`, `coverage-gate.py`'s `REQUIRED_FILES`, and the prose in
the RFC/ADRs/CONTRIBUTING were three lists that had to be edited together and had
already diverged (the docs said "14 logic files"; there were 17).

**Fixed.** `logic-manifest.txt` is now the single source, read by both scripts;
`CoverageManifestTests` pins its Swift-side copy against what `test.sh` actually
compiled, passed through the environment.

### F3 — `Preset.swift`: 63 lines of dead code held at 100% · **fixed**

v0.3.1 replaced the fixed preset set with user-configurable `Settings.presetMinutes`.
The `Preset` enum survived the change but nothing calls it any more: `PopoverView`
renders `model.presetMinutes` and calls `activateCustom`; `AppViewModel.activate(_ preset:)`
had no callers at all; `Preset.customMinutes` was a one-line alias for
`Duration.minutesToSeconds`.

So 63 source lines and 49 test lines existed only to keep each other at 100%. This
is the failure mode a coverage gate is least able to detect and most likely to
encourage — the gate asks "is this line executed by a test?", never "is this line
executed by the app?".

**Fixed.** Both files deleted; `activateCustom` calls `Duration.minutesToSeconds`
directly. Also dropped `GitHubRelease.htmlURL`, which the shim populated on every
release check and no one ever read.

### F4 — `test.sh` exported a `FIXTURES_DIR` pointing at a directory that does not exist · **fixed**

Removed. Its slot is now used for something real: the manifest handshake in F2.

---

## B. Correctness

### F5 — `extend` could push a session past the documented 24-hour ceiling · **fixed**

`Duration` declares `maxSeconds = 24 * 60 * 60` as *"a hard ceiling on any single
session"*, and `activate` enforces it via `Duration.clamp`. `TransitionPlanner.extend`
did not: it added raw seconds to the deadline, so extends accumulated without bound
and `-t` could reach any value. Twelve taps of "+1h" on a 20-hour session yielded a
32-hour assertion.

The interesting part is that the fix was already written and specified.
`Duration.add` — overflow-safe, capped at `maxSeconds` — exists, has tests, and has
its own Gherkin scenario describing exactly this use (*"Given a remaining duration
of 500 seconds and an extension of 300 seconds"*). It was simply never wired into
the planner, and because it was fully covered by its own unit tests, nothing
flagged that its only production caller was missing.

**Fixed.** `extend` now computes the new remaining through `Duration.add` and
derives the deadline from that. Three tests added, plus the scenarios in
`extend.feature`.

### F6 — `Settings.presetMinutes` normalised on write but not on read · **fixed**

The setter de-duplicated and sorted; the getter returned whatever was in the store.
Both `PopoverView` and `SettingsView` render the list with `ForEach(..., id: \.self)`,
so a store written by `defaults write`, a preferences sync, or an older build could
hand SwiftUI duplicate identities — which is undefined behaviour, not a warning.

An asymmetric read/write invariant is the kind of thing 100% coverage will happily
certify: the existing test wrote `[30, 5, 5, 105, 60]` and read back `[5, 30, 60, 105]`,
which passes whether or not the getter normalises, because the setter already did.

**Fixed.** The getter normalises too, and the new test writes the raw string
directly to the store to actually exercise the getter's path.

### F7 — `onError` and `onSessionEnded` were never wired · **fixed**

`SessionController` exposes four output hooks. `AppViewModel` connected two.

- **`onError`** — a `caffeinate` spawn that fails start-confirmation (the entire
  point of ADR 0013) was completely silent in production: the user clicks "Keep
  awake indefinitely", the cup stays empty, nothing explains why. The behaviour is
  specified in `activation.feature` ("*and surfaces an error*") and tested at the
  controller — the wire to the UI was just never run.
- **`onSessionEnded`** — the `.fireEnded` effect, planned by three separate
  transitions and asserted in both test files, reached a no-op closure. Its absence
  had a user-visible consequence: start a timed session while a trigger app is
  running, let it expire, and the Mac sleeps despite "keep awake while Zoom runs",
  because nothing re-evaluated the trigger until the running-app set next changed.

**Fixed.** `onError` publishes `startFailed`, shown in the popover. `onSessionEnded`
re-evaluates triggers, deferred one main-actor turn because `.fireEnded` is applied
*before* the state commit that clears `isActive`.

Two consequences worth noting. First, `.fireEnded` is emitted by expiry and by the
engine dying — **not** by low-battery auto-off — so the hand-back cannot resurrect a
session the battery policy just killed. Second, this made an existing latent
ordering hazard reachable: `toggle()` called `controller.handle(.toggle)` *before*
`triggers.manualDeactivated(...)`, so a hotkey toggle-off would have been
immediately undone by the re-evaluation. `toggle()` now settles trigger bookkeeping
first, matching what `stop()` already did.

### F8 — Every event republished the state, including the 1 Hz tick · **fixed**

`SessionController.commit` fired `onStateChange` unconditionally, so `.tick`,
`.willSleep`, stale-epoch callbacks, and no-op activations all pushed an identical
`AwakeState` into an `@Published` property — invalidating the whole popover view
tree once a second for a value that had not changed.

**Fixed.** `commit` returns early when `next == state`.

---

## C. Accessibility

### F9 — VoiceOver got strictly less information than the eye · **fixed**

The menu-bar item announced "NoDoze: awake" with no countdown, while sighted users
read "2h05m" right next to it. The duration pills announced their raw compact
labels — VoiceOver reads "1h45m" as a word, not a duration — and the large popover
countdown announced "38:20".

**Fixed.** `DurationFormatter` gained `spokenMinutes` / `spokenRemaining` (in
coverage, fully tested), and the menu-bar item, popover countdown, duration pills,
extend chips, and settings remove-buttons all carry spoken labels. `spokenRemaining`
rounds *up*, so a running session never announces "0 minutes".

---

## D. Documentation and build

### F10 — Docs describing the current code · **fixed**

- `CONTRIBUTING.md`'s architecture map was missing all ten files added in v0.2/v0.3
  (`HotkeyManager`, `TriggerPolicy`, `TriggerCoordinator`, `UpdateSchedule`,
  `UpdateInstaller`, `AppMonitor`, `DisplayMonitor`, …), still listed `Preset.swift`,
  described `PopoverView` as "`.glassEffect` presets" (it has not used `.glassEffect`
  in some time), and said "the 15 architecture decision records" when there are 18.
- `README.md` advertised the preset list as fixed, one release after making it
  configurable — the headline feature of v0.3.1 was invisible in the README.
- `CLAUDE.md` pointed at `Tests/PortsFakesTests.swift`, which does not exist.
- The RFC and ADRs 0004/0006 said "14 logic files".
- `presets-and-custom-duration.feature` still specified a fixed preset enum, and
  its `Duration.cap(100000, max: 14400)` scenarios described a two-argument function
  and a 4-hour ceiling that the code has never had.

All corrected against the code. ADR 0006 carries a dated amendment rather than a
silent rewrite, since an ADR is a record of a decision, not a description of HEAD.

### F11 — Release-workflow signing conditions were fragile · **fixed**

Both `if: env.APPLE_CERTIFICATE != ''` guards depended on an `env:` block declared
inside the very step being guarded. Whatever the current evaluation semantics, the
failure mode is silent and expensive — a release that quietly ships unsigned. The
secrets are now job-level `env`, so the guards read from a context that is
unambiguously established before the step is considered.

### F12 — Untagged `./build.sh --release` produced `NoDoze-universal.zip` · **fixed**

That is the deliberately stable filename the release workflow publishes for the
Homebrew cask. A local build with no tag reachable produced a file that looks
exactly like the distributed artifact. Now falls back to `NoDoze-dev.zip`.

---

## E. Observations not acted on

Deliberately left alone, with reasoning:

1. **Settings changes do not apply to a running session.** Toggling "allow the
   display to sleep" mid-session has no effect until the next activation, because
   flags are read at spawn time. Fixing it means a respawn-on-flags-change
   transition — a behaviour change needing its own ADR, not a cleanup.
2. **`lastUpdateCheck` is stamped before the check completes.** A persistent
   network failure therefore burns the day's attempt. Arguably correct as a
   throttle; genuinely ambiguous, so it is the maintainer's call.
3. **`docs/research/*` still says "14 logic files".** Left as-is: it is a dated
   research artifact, and rewriting it would misrepresent what was known then.
4. **The debounce specified for extend (250 ms, `extend.feature`) is not
   implemented.** The planner is synchronous and the UI has no repeat-rate problem
   today, so this is a spec-vs-code gap to resolve by deciding whether the
   requirement is still wanted — not by adding a timer nobody asked for.
5. **`Info.plist` has no `LSApplicationCategoryType` or copyright string.**
   Distribution polish, outside a cleanup sweep.

---

## Result

| | Before | After |
|---|---|---|
| Tests | 168 | 175 |
| Logic files at 100% | 16 | 15 (one was dead) |
| Manifest copies | 3 | 1 |
| Unclassified files possible in `Sources/` | yes | no — fails the suite |
| Unwired controller hooks | 2 of 4 | 0 |

`just check` — lint, format, tests, and the 100% gate — passes.

---

**Follow-up:** the observations in §E, plus three gaps this review left open (the
intent logic outside the boundary, no integration test, the unenforced shim rule),
are addressed in [review 0002](0002-hardening-sweep.md).
