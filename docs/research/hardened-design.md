I have everything I need to produce the final hardened design. The two critics raised substantive, empirically-grounded issues that I'll incorporate. Let me write the ground-truth document directly.

The key hardening changes I'm incorporating from the critiques:
1. **Monotonic clock + sleep/wake reconciliation** (7th port) — the biggest correctness fix
2. **Pure "transition planner"** that emits effect plans so spawn/handoff/sleep/start-failure logic becomes 100%-coverable
3. **Spawn-before-kill handoff** (no zero-assertion gap) + extend debounce
4. **Engine start-verification** before committing to awake state
5. **Info.plist in the .xctest bundle** + profraw-exists check in the gate
6. **Centralized clamp** at SessionController boundary
7. **Defensive DurationFormatter** + LoginItem status-mapping moved into pure code
8. **Honest Caffeinated-parity framing** (clamshell, AC-only -s)

Here is the final design.

---

# Awake — Final Hardened Design (Source of Truth for RFC + ADRs)

> Codename **Awake**: an open-source macOS menu-bar app that wraps `/usr/bin/caffeinate` to keep a Mac awake for a preset duration or indefinitely. Mirrors the **StatusBar** reference standard (pure `swiftc`, no SPM/Xcode project) with two deltas: a primary **`justfile`** and a **hard 100% coverage gate** on the logic layer.
>
> This document supersedes the prior design JSON. Every change below traces to a specific adversarial critique that was empirically reproduced on macOS 26.5 / Swift 6.2 / Xcode llvm-cov.

---

## 0. What changed vs the prior design (critique reconciliation)

| # | Critique (verified) | Resolution in this design |
|---|---|---|
| C1 | "kernel `-t` is authoritative even if app suspended" is **FALSE** for default `-d -i` (idle assertions only; process frozen during sleep → `-t` drifts). | **Monotonic time** (`mach_continuous_time`, advances during sleep) is the source of truth for remaining-duration; **7th port** `SystemPowerObserving` (NSWorkspace will/didWake) triggers reconciliation; on wake we recompute remaining and **respawn** caffeinate with a fresh `-t`. Wall-clock `Date` is **display-only**. |
| C2 | `caffeinate -w <deadPID>` exits in ~9ms → silent "awake" icon over a sleeping Mac if spawn fails / exits immediately. | Engine reports **`didStartSuccessfully`** (handler not fired within a grace beat). SessionController only transitions to `awake*` on confirmed start; otherwise stays `idle` and surfaces an error. FakeEngine can simulate immediate-exit. |
| C3 | Zero-assertion window + notification storm on every `extend()`/re-activate (SIGTERM→respawn). | **Spawn-before-kill handoff** (overlap, then SIGTERM old). **Debounce** rapid extends/activations (coalesce within 250ms). |
| C4 | `activate(.timed(0))`, `extend(by: 0)`, `awake://start?minutes=0` unguarded at the SessionController boundary. | **Centralized clamp** in `SessionController.activate/extend` (and a pure `Duration.clamp`). `seconds <= 0` ⇒ no-op, stay idle, no notification. |
| C5 | NTP/DST/manual clock jump corrupts a `Date` deadline. | Monotonic base (C1) makes remaining-duration immune to wall-clock jumps. |
| C6 | The 100% gate covers math but **not** spawn/handoff/sleep/start-failure (those live in excluded shims). | **Pure `TransitionPlanner`**: `(state, event, MonoInstant) -> [Effect]`. All ordering/dedup/handoff/start-failure/sleep-reconciliation decisions are pure and **in-coverage**; shims become literal effect interpreters. |
| C7 | `.xctest` bundle from `-emit-library`+`-bundle` has **no Info.plist** → `xcrun xctest` fails with a misleading "executable couldn't be located". | `test.sh --coverage` **writes `Contents/Info.plist`**; gate **asserts ≥1 `.profraw` exists** before trusting `cov.json`. Pipeline is a **new standalone script**, not "verbatim StatusBar". |
| C8 | `AwakeRoute.apply(to:)`, `LoginItem.status` mapping, and dedup are real branching logic slated for excluded files. | `apply(to:)` returns a pure `RouteEffect` (in-coverage); `LoginItem` status→`isEnabled` mapping moved to a pure `LoginItemStatus.resolve` (in-coverage); dedup epoch lives in `SessionController` (in-coverage). |
| C9 | `DurationFormatter` naive impl yields `"00:-5"`; region gate trap. | Defensive `String(format:"%02d")` arithmetic, **clamp negatives in the formatter** with a tested branch. No `DateComponentsFormatter`. |
| C10 | URL `minutes=-5/0/abc/overflow` untested; clamping location undefined. | Parse stays permissive (raw `Int?`); **clamp at apply** via shared `Duration.clamp`; dedicated BDD per branch. |
| C11 | Battery threshold flapping (19/20/19) — no hysteresis. | **Hysteresis** in pure `BatteryPolicy` (auto-off at `≤ low`, re-arm only above `low + margin`). |
| C12 | Clamshell-on-battery impossible with caffeinate; "fully-featured Caffeinated alternative" is misleading. | Re-framed marketing (idle-sleep only); **AC-only "keep awake with lid closed" toggle adds `-s`**, labeled AC-only; clamshell limitation in README first paragraph. |

---

## 1. Architecture overview + coverage-boundary diagram

**Thesis (unchanged, now hardened): a hexagonal core.** All decisions live in **pure, synchronous, deterministic** functions/types. Every impure dependency is a **port** (protocol). The novel hardening is the **`TransitionPlanner`**: instead of SessionController calling ports imperatively in some order, a pure planner maps `(state, event, now)` to an ordered list of `Effect`s; SessionController (a thin in-coverage applier) hands those effects to the shims, which are literal interpreters with **zero branches**. This pulls the genuinely risky logic (spawn ordering, handoff, start-failure, sleep reconciliation, dedup) **into** the 100% gate.

### Seven ports
1. `SleepPreventing` — caffeinate engine (`start(arguments:) -> Bool` confirms live start; `terminationHandler`; `stop()`).
2. `MonotonicClock` — `nowMono() -> MonoInstant` (`mach_continuous_time`, advances across sleep) **and** `wallNow() -> Date` (display only).
3. `Scheduler` — cancellable one-shot/periodic timer → `Cancellable`.
4. `PIDProviding` — `currentPID: Int32` (read live at spawn).
5. `LoginItemControlling` — `status: LoginItemRawStatus`; `register()`/`unregister() throws`.
6. `ReleaseChecking` — `fetchLatest() async throws -> GitHubRelease` (the **only** async surface; never in-coverage).
7. `SystemPowerObserving` — emits `.willSleep` / `.didWake` / `.lowPower(BatterySnapshot)` callbacks (NSWorkspace + IOKit). **New (C1).**

Plus `KeyValueStore` (settings) and `Notifying` (UN* fire/cancel) as effect-sink ports.

### Module / dependency diagram (coverage boundary explicit)

```
                       ┌──────────────────────────────────────────────────────────────┐
   IN COVERAGE (100%   │                        LOGIC CORE                             │
   region/line/func    │   pure value types + deterministic functions + planner        │
   gate; compiled into │                                                              │
   libAwakeCore.dylib) │   AwakeState.swift        AwakeMode/AwakeState/MonoInstant    │
                       │   TransitionPlanner.swift  (state,event,now)->[Effect]  ★core │
                       │   SessionController.swift  applies Effects via ports, holds    │
                       │                            epoch dedup + clamp + start-confirm │
                       │   CaffeinateArguments.swift argv builder (pure)                │
                       │   Duration.swift           clamp(<=0 -> nil), add, cap         │
                       │   Preset.swift             preset<->seconds<->label, validate  │
                       │   DurationFormatter.swift  defensive mm:ss / h:mm:ss           │
                       │   AwakeRoute.swift          parse(URL)->Route ; route->effect  │
                       │   Settings.swift            model + migration over KeyValueStore│
                       │   LoginItemStatus.swift     raw status -> isEnabled/needsApprove│
                       │   UpdateCheck.swift         pickUpdate(current,release) (sync)  │
                       │   BatteryPolicy.swift       hysteresis auto-off decision        │
                       │   Ports.swift               all 9 protocol decls + Effect enum  │
                       └───────────────▲───────────────────────────────▲────────────────┘
                                       │ conforms to ports             │ conforms to ports
   ────────────────────────────────────┼───────────────────────────────┼────────────────────
   EXCLUDED from gate (compiled into   │                               │
   release app via build.sh; NEVER     │  IO-SHIMS (thin, zero-branch)  │  VIEW / ENTRY
   into libAwakeCore.dylib; also       │  CaffeinateEngine.swift  ──────┘  AwakeApp.swift  @main + composition root
   matched by -ignore-filename-regex)  │  SystemServices.swift  (clock/sched/pid/kvstore)  AppViewModel.swift  Observable bridge
                                       │  PowerObserver.swift   (NSWorkspace+IOKit) ★new    MenuBarLabelView.swift
                                       │  LoginItem.swift       (SMAppService; calls         PopoverView.swift  (.glassEffect)
                                       │                         LoginItemStatus.resolve)     SettingsView.swift
                                       │  ReleaseChecker.swift  (URLSession)
                                       │  Notifier.swift        (UNUserNotificationCenter)
                                       └────────────────────────────────────────────────────
```

**Rule of the boundary:** a file is in-coverage **iff** it has **zero** `Process`/`SMAppService`/`URLSession`/`UN*`/`IOKit`/`NSWorkspace`/`Timer`/`Date()`/`UserDefaults` direct calls and **zero** SwiftUI/AppKit bodies. The shim audit rule (C8): **an io-shim may contain no `if`/`guard`-with-logic/`??`/`switch`-with-branches** — any such branch must be lifted to a tested pure function. `LoginItemStatus.resolve` and `TransitionPlanner` exist precisely to satisfy this.

---

## 2. SessionController state machine (final)

### States
- `idle` — no caffeinate child, no scheduler armed, menu-bar shows empty cup.
- `awakeIndefinite(epoch)` — caffeinate running with `flags -w <pid>` (no `-t`); no expiry scheduler; full cup; no countdown.
- `awakeUntil(deadlineMono: MonoInstant, displayDeadline: Date, epoch)` — caffeinate running with `flags -t <remaining> -w <pid>`; UI scheduler armed; full cup + countdown.

`epoch` is a monotonically incrementing `UInt64` session id. It is the **dedup key**: any callback (scheduler expiry, engine termination, notification) carries the epoch it was created under and is **ignored if it does not match the current epoch** (C8/dedup).

### Why wall-clock-**display** but **monotonic-authoritative** remaining-time (C1/C5)
- **Remaining-duration math uses `MonoInstant` from `mach_continuous_time`**, which **advances during system sleep** and is **immune to NTP/DST/manual clock changes**. `remaining = max(0, deadlineMono - clock.nowMono())`.
- We **also** store a `displayDeadline: Date` purely so the popover can show an absolute "until 3:45 PM"; it is never used for expiry decisions.
- caffeinate's `-t <seconds>` is passed the **integer remaining** at spawn, so the kernel timer and our monotonic timer agree **while awake**. Across a real sleep they **diverge** (process frozen → `-t` pauses; monotonic advances), so on `.didWake` we **reconcile**: recompute `remaining`; if `≤ 0` → expire now; else **respawn** caffeinate with the corrected `-t` (handoff, §crash-safety). This is the explicit fix to the false "kernel authoritative under suspension" claim.

> Rejected alternative (interval-only countdown with no `Date`): loses the "expires at HH:MM" display and a stable anchor for the Settings "restore last session" feature. Rejected alternative (wall-clock `Date` authoritative): breaks on NTP/DST jumps (C5). Monotonic-authoritative + wall-clock-display is the only option that satisfies both sleep-survival and clock-jump-immunity.

### Events
`activate(.indefinite)` · `activate(.timed(seconds))` · `deactivate()` · `extend(by: seconds)` · `tick()` · `schedulerExpired(epoch)` · `engineTerminated(epoch)` · `engineFailedToStart(epoch)` · `lowPower(BatterySnapshot)` · `toggle()` · `didWake()` · `willSleep()` · `quit()`

### Full transition table

| Current state | Event | Next state | Effects (ordered, emitted by `TransitionPlanner`) |
|---|---|---|---|
| `idle` | `activate(.indefinite)` | `awakeIndefinite(e)` | `[spawn(argv: flags+[-w pid], epoch:e)]` then on confirm commit; on fail → `idle` |
| `idle` | `activate(.timed s)`, `s>0` | `awakeUntil(now+s, e)` | `[spawn(argv: flags+[-t s,-w pid], e), armScheduler(s, e), scheduleNotification(s, e)]` |
| `idle` | `activate(.timed s)`, `s<=0` | `idle` | `[]` (clamp no-op, C4) |
| `idle` | `toggle()` | (activate lastPreset) | same as the matching activate |
| `idle` | `engineTerminated/_FailedToStart/schedulerExpired(any)` | `idle` | `[]` (stale epoch ignored) |
| `awakeIndefinite(e)` | `activate(.timed s>0)` | `awakeUntil(now+s, e+1)` | `[spawnNew(timed argv, e+1), confirmStart, stopOld(e), armScheduler, scheduleNotification]` (spawn-before-kill, C3) |
| `awakeIndefinite(e)` | `activate(.indefinite)` (re-tap) | `awakeIndefinite(e)` | `[]` (debounced no-op, C3) |
| `awakeIndefinite(e)` | `extend(by:_)` | `awakeIndefinite(e)` | `[]` (documented no-op; old engine untouched — **asserted**, C-gap) |
| `awakeIndefinite(e)` | `deactivate()` / `toggle()` | `idle` | `[nilHandler(e), stop(e)]` |
| `awakeIndefinite(e)` | `engineTerminated(e)` | `idle` | `[syncIdle]` (external kill; authoritative) |
| `awakeIndefinite(e)` | `lowPower(snap)` if `BatteryPolicy.shouldAutoOff` | `idle` | `[nilHandler(e), stop(e), notifyAutoOff]` |
| `awakeIndefinite(e)` | `didWake()` | `awakeIndefinite(e)` | `[]` (indefinite needs no reconciliation) |
| `awakeUntil(d,e)` | `tick()` | `awakeUntil(d,e)` | `[publishRemaining]` (no state change) |
| `awakeUntil(d,e)` | `extend(by: s>0)` (debounced) | `awakeUntil(d+s, e+1)` | `newRem=(d-now)+s`; `[spawnNew(-t newRem, e+1), confirmStart, stopOld(e), reArmScheduler(newRem,e+1), cancelNotification(e), scheduleNotification(newRem,e+1)]` |
| `awakeUntil(d,e)` | `extend(by: s<=0)` | `awakeUntil(d,e)` | `[]` (clamp no-op, C4) |
| `awakeUntil(d,e)` | `activate(.indefinite)` | `awakeIndefinite(e+1)` | `[spawnNew(indef,e+1), confirmStart, stopOld(e), cancelScheduler(e), cancelNotification(e)]` |
| `awakeUntil(d,e)` | `activate(.timed s>0)` (re-activate) | `awakeUntil(now+s, e+1)` | handoff spawn-before-kill + re-arm + reschedule |
| `awakeUntil(d,e)` | `deactivate()` / `toggle()` | `idle` | `[nilHandler(e), cancelScheduler(e), stop(e), cancelNotification(e)]` |
| `awakeUntil(d,e)` | `schedulerExpired(e)` | `idle` | `[nilHandler(e), stop(e), fireEnded(e)]` (epoch-guarded; fires once) |
| `awakeUntil(d,e)` | `engineTerminated(e)` | `idle` | `[cancelScheduler(e), syncIdle, fireEnded(e)]` (epoch-guarded; deduped vs schedulerExpired) |
| `awakeUntil(d,e)` | `engineFailedToStart(e)` (immediate exit) | `idle` | `[cancelScheduler(e), cancelNotification(e), surfaceError]` (C2: never show awake) |
| `awakeUntil(d,e)` | `lowPower(snap)` if auto-off | `idle` | `[nilHandler(e), cancelScheduler(e), stop(e), cancelNotification(e), notifyAutoOff]` |
| `awakeUntil(d,e)` | `didWake()` | `awakeUntil(reconciled, e+1)` or `idle` | reconcile: `rem=max(0, d-nowMono)`; if `rem==0` → `[nilHandler(e),stop(e),fireEnded(e)]`→`idle`; else `[spawnNew(-t rem,e+1),confirmStart,stopOld(e),reArmScheduler(rem,e+1)]` (C1) |
| any active | `willSleep()` | unchanged | `[]` (no action; monotonic survives — documented) |
| any | `quit()` | `idle` | `[nilHandler(cur), stop(cur)]` then app terminates; `-w pid` is the backstop if we crash before this runs |

### How the four guarantees are met

1. **Crash-safety (`-w <pid>`):** every `spawn` argv **always** ends `-w <ProcessInfo.processInfo.processIdentifier>` read **live at spawn** (never cached, C2). If the app crashes/force-quits, the kernel auto-releases the assertion ~1–2s after our PID dies (verified; without `-w`, caffeinate reparents to launchd PPID 1 and asserts forever — verified by both critics finding stale orphans).
2. **Explicit termination:** `terminationHandler` is **nil'd before** any deliberate `stop()`/`SIGTERM` so the deliberate kill never produces a spurious `engineTerminated`. The handler that *does* fire (external kill, kernel `-t`) is **authoritative** and collapses to `idle`.
3. **Dedup / single-process:** the **`epoch`** guard means `schedulerExpired(e)` + `engineTerminated(e)` for the same session fire `fireEnded` **exactly once** (whichever arrives first bumps to `idle`; the second is a stale epoch → ignored). Spawn-before-kill **handoff** keeps **at most one** owned child after the old one is SIGTERM'd, and there is **never a zero-assertion window** (C3). `engineFailedToStart` ensures we never commit to `awake*` without a **confirmed live** child (C2).
4. **Cleanup-on-quit:** `quit()` nils handler + `stop()`s the current child before `NSApp.terminate`; `-w pid` is the backstop for the crash path. The shim's `start` returns `false` (→ `engineFailedToStart`) if the child has already terminated within the grace beat.

---

## 3. Source & Test files + coverage classification

### Sources/ (release app compiles **all**; coverage dylib compiles only `kind: logic`)

| File | Kind | In coverage | Notes |
|---|---|---|---|
| `AwakeApp.swift` | entry | ❌ | `@main`, composition root, `statusItem` KVC + right-click NSMenu + `application(_:open:)` hand-off. Zero logic. |
| `TransitionPlanner.swift` | logic | ✅ | **★ pure** `plan(state,event,nowMono) -> [Effect]`. Heart of correctness. |
| `SessionController.swift` | logic | ✅ | applies `[Effect]` via ports; holds epoch, clamp, start-confirmation, reconciliation wiring. No direct impure calls. |
| `AwakeState.swift` | logic | ✅ | `AwakeState`, `AwakeMode`, `MonoInstant`, `Effect` enum, helpers. |
| `CaffeinateArguments.swift` | logic | ✅ | `caffeinateArguments(flags:seconds:pid:) -> [String]`; `AssertionFlags` (`.fullyAwake = -d -i`, `.allowDisplaySleep = -i`, `.clamshellAC = +-s`). |
| `Duration.swift` | logic | ✅ | `clamp(seconds) -> Int?` (`<=0 -> nil`), `add`, `cap(maxSeconds)`. Centralized boundary clamp (C4). |
| `Preset.swift` | logic | ✅ | preset set, `seconds`, labels, custom validation. |
| `DurationFormatter.swift` | logic | ✅ | defensive `secondsToClock`/`coarseRemainingLabel` (clamps `<0`, C9). |
| `AwakeRoute.swift` | logic | ✅ | `parse(URL) -> AwakeRoute?`; `effect(for:) -> RouteEffect` (pure; C8). |
| `Settings.swift` | logic | ✅ | model + migration over `KeyValueStore`. |
| `LoginItemStatus.swift` | logic | ✅ | `resolve(raw) -> (isEnabled, needsApproval, notFound)` (C8). |
| `UpdateCheck.swift` | logic | ✅ | `compareVersions`, `pickUpdate(current:release:)` — **fully synchronous** (C-async). |
| `BatteryPolicy.swift` | logic | ✅ | `shouldAutoOff` with **hysteresis** (C11). |
| `Ports.swift` | logic | ✅ | 9 port protocols + `Cancellable` + `Effect`/`RouteEffect` enums. |
| `CaffeinateEngine.swift` | io-shim | ❌ | `Process(/usr/bin/caffeinate)`; `start->Bool` (alive after grace beat), `stop` (SIGTERM, handler nil'd first). |
| `SystemServices.swift` | io-shim | ❌ | `SystemMonotonicClock` (`mach_continuous_time`+`Date()`), `TimerScheduler`, `SystemPIDProvider`, `UserDefaultsStore`. |
| `PowerObserver.swift` | io-shim | ❌ | **new**: NSWorkspace will/didWake + IOKit `IOPSCopyPowerSourcesInfo` → `SystemPowerObserving`. |
| `LoginItem.swift` | io-shim | ❌ | `SMAppService.mainApp.register/unregister`; maps `.status` via `LoginItemStatus.resolve`. |
| `ReleaseChecker.swift` | io-shim | ❌ | `URLSession` GET releases/latest. |
| `Notifier.swift` | io-shim | ❌ | `UNUserNotificationCenter` fire/cancel. |
| `AppViewModel.swift` | view | ❌ | `@MainActor ObservableObject` bridge. |
| `MenuBarLabelView.swift` | view | ❌ | cup glyph + throttled coarse countdown. |
| `PopoverView.swift` | view | ❌ | `.glassEffect`, presets, `TimelineView(.periodic)` countdown. |
| `SettingsView.swift` | view | ❌ | Form; toggles call ports; decisions tested via Settings/LoginItemStatus. |

### Tests/ (compiled into the XCTest bundle; `@testable import AwakeCore`)

`TransitionPlannerTests.swift`, `SessionControllerTests.swift`, `CaffeinateArgumentsTests.swift`, `DurationTests.swift`, `PresetTests.swift`, `DurationFormatterTests.swift`, `AwakeRouteTests.swift`, `SettingsTests.swift`, `LoginItemStatusTests.swift`, `UpdateCheckTests.swift`, `BatteryPolicyTests.swift`, `PortsFakesTests.swift` (exercises the fakes themselves), plus **`Fakes/`** (FakeEngine recording argv + simulating immediate-exit/termination, FakeClock with settable mono+wall, FakeScheduler firing synchronously, FakePID, FakeLoginItem that can throw, FakeKeyValueStore, FakePowerObserver, FakeNotifier recording fire/cancel by epoch).

### Honest exclusion statement
The 100% region/line/function gate covers **only** the 14 `logic` files above. Excluded: `@main` entry, 4 SwiftUI/AppKit views, the `AppViewModel` bridge, and **6 io-shims**. They are excluded because under `xcrun xctest` there is no headless event loop for SwiftUI/AppKit, and the shims perform real, non-deterministic, or environment-mutating syscalls (spawning `/usr/bin/caffeinate` would literally keep the CI runner awake; SMAppService mutates real login state; URLSession hits the network; UN*/IOKit/NSWorkspace need the system). **What makes the 100% credible (and the direct answer to C6):** every *decision* that used to live in a shim has been lifted into a pure, in-coverage file — `TransitionPlanner` (ordering/handoff/dedup/reconciliation/start-failure), `LoginItemStatus.resolve` (status mapping), `BatteryPolicy` (hysteresis), `AwakeRoute.effect` (route dispatch). The shims are reduced to **literal effect interpreters with zero branches**, enforced by the shim-audit rule and a test (`CoverageManifestTest`) that pins the exact in-coverage file list so a file accidentally added to the dylib invocation can't silently change the denominator (C-gap). The release build (`build.sh`, `-O`, no coverage flags) compiles **all** files, so nothing is uncompiled in production.

---

## 4. Final ADR list

| ADR | Title | One-line decision |
|---|---|---|
| 001 | Engine is a `caffeinate` subprocess with `-w <ownPID>` self-heal | Wrap `/usr/bin/caffeinate` via `Process`, always append `-w <live PID>`, behind `SleepPreventing`; argv from pure `caffeinateArguments()`. |
| 002 | Monotonic-authoritative timing with sleep/wake reconciliation | Remaining-duration uses `mach_continuous_time` (survives sleep, immune to clock jumps); `-t` is a same-session hint; on `.didWake` recompute and respawn; wall-clock `Date` is display-only. |
| 003 | Assertion flags default `-d -i`; "allow display sleep" → `-i`; "lid-closed (AC-only)" → `+-s`; `-m`/`-u` deferred | Screen-on by default; one toggle drops `-d`; an explicitly AC-only-labeled toggle adds `-s` for clamshell. |
| 004 | Pure `swiftc` build — no SPM, no Xcode project | Compile `Sources/*.swift` as one unit via `build.sh`; tests into an XCTest bundle via `test.sh`, run with `xcrun xctest`. |
| 005 | `justfile` is the primary command runner (thin `Makefile` mirror) | `just` recipes drive everything; lefthook + CI call `just`; `Makefile` mirrors for muscle-memory. |
| 006 | Hard 100% coverage gate on the logic layer via `-profile-*` + `llvm-cov` (REGION primary) | Instrument only logic files into `libAwakeCore.dylib`; merge `.profraw`; `coverage-gate.py` fails CI unless every included file is 100% region/line/function. |
| 007 | `MenuBarExtra(.window)` popover + right-click `NSMenu` via `statusItem` KVC key | Popover for the live `TimelineView` countdown; right-click NSMenu (Settings/About/Quit) via the private `statusItem` key + local event monitor. |
| 008 | Launch-at-login via `SMAppService.mainApp`; status mapping is pure | `register()/unregister()` behind a port; `.status` → `isEnabled/needsApproval/notFound` mapped by tested `LoginItemStatus.resolve`; surface `.notFound` as "move to /Applications". |
| 009 | `awake://` URL scheme ships in v1 (pure parse, pure effect, MainActor apply) | `AwakeRoute.parse` + `AwakeRoute.effect` are in-coverage; only the `application(_:open:)` hand-off is excluded. |
| 010 | Target macOS 26 with Liquid Glass SwiftUI | `LSMinimumSystemVersion 26.0`, `-target arm64-apple-macosx26.0` (+x86_64 for release lipo), `.glassEffect`. |
| 011 | Distribution via Homebrew cask in `alexnodeland/homebrew-tap` | `Casks/awake.rb` (`version :latest`, `sha256 :no_check`, `Awake-universal.zip`, zap trash); tag-driven universal + codesign + notarize release. |
| 012 | Pure `TransitionPlanner` emits an `Effect` plan; shims are literal interpreters | `(state,event,nowMono) -> [Effect]` makes spawn ordering, handoff, dedup, start-failure, and sleep-reconciliation 100%-coverable; shims have zero branches. |
| 013 | Spawn-before-kill handoff + start confirmation + debounce | On extend/re-activate, spawn the new child and confirm it's alive **before** SIGTERM'ing the old (no zero-assertion gap); coalesce activations within 250ms. |
| 014 | Battery auto-off uses hysteresis | Auto-off at `≤ low%` on battery; re-arm only above `low% + margin` to prevent flapping. |
| 015 | Honest Caffeinated-parity scope & framing | v1 is "a free menu-bar caffeinate (idle-sleep)"; clamshell-on-battery is impossible and stated in the README's first paragraph; global hotkey/triggers are v2. |

---

## 5. Feature list — v1 (must-have) vs v2 (roadmap)

### v1 (ships)
- On/off **toggle**; presets **5/10/15/30 min + 1/2/4 hr**; **custom duration**; **indefinite**.
- **Live countdown** (mm:ss / h:mm:ss popover; coarse `9m` menu-bar, throttled).
- **Extend / add-time** (spawn-before-kill handoff, debounced).
- **Allow-display-sleep** toggle (`-d`→drop); **AC-only "keep awake with lid closed"** toggle (`+-s`, labeled AC-only) — the honest clamshell answer (C12).
- **Launch-at-login** (SMAppService; `.notFound` → "move to /Applications" guidance).
- **Low-battery auto-off** with **hysteresis** (C11).
- **Sleep/wake survival** with reconciliation (C1); **clock-jump immunity** (C5).
- **Start-failure safety** — never show "awake" without a confirmed assertion (C2).
- **`awake://`** scheme (`start`/`start-indefinite`/`stop`/`toggle`/`extend`) with clamped minutes (C4/C10).
- **Expiry notification** (fires exactly once via epoch dedup).
- **Restore-last-session / activate-on-launch** toggle (persisted, pure — cheap parity win pulled into v1 per C-parity).
- Light/dark/system appearance; **quit**; **GitHub Releases update check** (sync decision logic).

### v2 (roadmap, explicitly deferred — with honest reasons)
- **Global hotkey** (needs Accessibility + Carbon event loop → excluded from coverage; highest-value deferral).
- **Triggers** (app-running / Wi-Fi SSID / CPU / **external-display** — Amphetamine's signature feature).
- **Fast-user-switch & screen-lock deactivation** (behavioral/privacy default to settle).
- **`-u` "turn display on"**, **`-m` disk-idle** (Advanced section, AC-only labeling).
- **Sparkle in-app updates** (hooks dormant in v1).

**Framing decision (C12):** README headline is "**Awake — a free menu-bar caffeinate**", not "fully-featured Caffeinated alternative", until hotkey + triggers land. The clamshell-on-battery limitation is stated in the **first paragraph**.

---

## 6. BDD feature/scenario list (Given/When/Then) — tagged by test file

> Every scenario maps to a logic file in coverage. Async assertions are avoided entirely (all in-coverage functions are synchronous, C-async).

### `TransitionPlannerTests.swift`
- **Timed activation plan:** Given `idle`, `now=T0`, `pid=4242`; When `plan(idle, activate(.timed 1800), T0)`; Then effects == `[spawn(['-d','-i','-t','1800','-w','4242'], e), armScheduler(1800,e), scheduleNotification(1800,e)]`.
- **Indefinite plan has no `-t`/scheduler:** Given `idle`; When `plan(.., activate(.indefinite),..)`; Then `[spawn(['-d','-i','-w','4242'], e)]` only.
- **Allow-display-sleep drops `-d`:** Given flags `.allowDisplaySleep`; Then argv `['-i','-t','600','-w','4242']`.
- **Clamshell-AC adds `-s`:** Given flags `.clamshellAC`; Then argv contains `'-s'`.
- **Extend plan is spawn-before-kill:** Given `awakeUntil(d,e)`, `now=T0+100` (500 left); When `plan(.., extend(300), now)`; Then ordered `[spawnNew(-t 800, e+1), confirmStart, stopOld(e), reArmScheduler(800,e+1), cancelNotification(e), scheduleNotification(800,e+1)]`.
- **Extend on indefinite is a no-op (engine untouched):** Then effects == `[]` (C-gap: explicitly assert no spawn/stop).
- **Clamp no-ops:** `activate(.timed 0)` / `extend(0)` → `[]` (C4).
- **didWake reconcile, still time left → respawn:** Given `awakeUntil` with 200s mono-remaining; When `plan(.., didWake, now)`; Then `[spawnNew(-t 200,e+1),confirmStart,stopOld(e),reArmScheduler]`.
- **didWake reconcile, expired during sleep → end once:** Given mono-remaining 0; Then `[nilHandler(e),stop(e),fireEnded(e)]` → idle.
- **Dedup: schedulerExpired then engineTerminated same epoch → fireEnded once:** second event (stale path) yields `[]`.
- **Stale-epoch callbacks ignored:** `engineTerminated(e-1)` in `awakeUntil(_,e)` → `[]`.
- **engineFailedToStart → never awake:** Given timed activation; When `engineFailedToStart(e)`; Then `[cancelScheduler(e),cancelNotification(e),surfaceError]` → `idle` (C2).

### `SessionControllerTests.swift`
- **Confirmed start commits to awake; FakeEngine immediate-exit stays idle** (C2).
- **Deactivate nil's handler before stop, cancels scheduler+notification, → idle.**
- **Unexpected engineTerminated from indefinite → idle (icon empties).**
- **Idempotent/handoff: re-activate while active → exactly one owned child, old stopped after new confirmed** (C3).
- **Tick updates published remaining, no state change.**
- **Centralized clamp: `activate(.timed(0))`/`extend(by:0)` are no-ops, no notification scheduled** (C4).
- **didWake respawns with corrected `-t`; FakeClock mono advanced by sleep delta** (C1).
- **lowPower drives `BatteryPolicy`; auto-off stops engine and notifies.**

### `CaffeinateArgumentsTests.swift`
- Each flag permutation (`-d -i`, `-i`, `+-s`, `+-t`, `+-w`) → exact argv; every flag char branch hit.
- `seconds=nil` (indefinite) omits `-t`; always ends `-w <pid>`.

### `DurationTests.swift`  (C4/C10)
- `clamp(0)==nil`, `clamp(-5)==nil`, `clamp(600)==600`; `cap(seconds, max)` enforced; `add` overflow-safe.

### `DurationFormatterTests.swift`  (C9)
- `secondsToClock(541)=="09:01"`, `(7325)=="2:02:05"`, `(0)=="00:00"`, `(-5)=="00:00"` (negative clamp branch), `(360000)` 3-digit-hour path.
- `coarseRemainingLabel(541)=="9m"`.

### `AwakeRouteTests.swift`  (C10)
- `awake://start?minutes=30` → `.start(30)`; `awake://start` → `.startIndefinite`; `stop`/`toggle` → `.stop`/`.toggle`; `extend?minutes=15` → `.extend(15)`.
- Foreign scheme (`https://`, `caffeine://`) → `nil`.
- `minutes=-5`, `minutes=0`, `minutes=abc`, `minutes=<overflow>` → parse permissively / `nil`; **`effect(for:)` clamps via `Duration.clamp`** so the resulting `RouteEffect` for `-5`/`0` is a no-op (every reject/clamp branch has a test).

### `PresetTests.swift`
- Each preset → seconds (300/600/900/1800/3600/7200/14400, indefinite→nil); custom `<=0` rejected; labels human-readable.

### `LoginItemStatusTests.swift`  (C8)
- `resolve(.enabled)` → `isEnabled`; `.notRegistered` → off; `.requiresApproval` → `needsApproval` (System Settings branch); `.notFound` → guidance branch. All four arms covered.

### `SettingsTests.swift`
- Appearance round-trips `.dark` via in-memory store; defaults to `.system`; **enable** toggles `loginItem` and reflects state; **enable that throws reverts** the toggle; **disable** unregisters; migration path covered.

### `UpdateCheckTests.swift`  (sync only)
- `1.0.0` vs `v1.1.0` (zip asset) → available, downloadURL set; `1.2.0` vs `1.2.0`/`1.1.0` → not available; leading-`v` strip → `orderedSame`; newer version with **no zip asset** → downloadURL `nil`.

### `BatteryPolicyTests.swift`  (C11)
- `19% not-charging, low=20` → auto-off true; `20% exactly` boundary (define: auto-off true at `<=`); `15% charging` → false; `no-battery/unknown snapshot` → false; **hysteresis:** after auto-off at 19%, re-arm only above `low+margin` (e.g. 25%), so 21% does **not** re-enable.

### `PortsFakesTests.swift`
- FakeEngine records argv and can simulate `start→false` and `terminationHandler()`; FakeScheduler fires synchronously and reports cancellation; FakeClock mono/wall settable independently; `CoverageManifestTest` pins the exact in-coverage file set (C-gap).

---

## 7. Coverage tooling pipeline (exact)

### `test.sh --coverage` (new standalone script — **not** a verbatim StatusBar reuse, C7)

**Step 1 — instrumented logic dylib (logic files only):**
```sh
swiftc -profile-generate -profile-coverage-mapping -enable-testing \
  -emit-library -emit-module -module-name AwakeCore \
  -target arm64-apple-macosx26.0 -sdk "$(xcrun --show-sdk-path)" \
  -o .build-tests/libAwakeCore.dylib \
  Sources/TransitionPlanner.swift Sources/SessionController.swift Sources/AwakeState.swift \
  Sources/CaffeinateArguments.swift Sources/Duration.swift Sources/Preset.swift \
  Sources/DurationFormatter.swift Sources/AwakeRoute.swift Sources/Settings.swift \
  Sources/LoginItemStatus.swift Sources/UpdateCheck.swift Sources/BatteryPolicy.swift \
  Sources/Ports.swift
```
*(The coverage MAP lives in this dylib → `llvm-cov` is pointed here, not the `.xctest`.)*

**Step 2 — instrumented xctest bundle linking the dylib:**
```sh
PLATFORM="$(xcode-select -p)/Platforms/MacOSX.platform/Developer"
mkdir -p .build-tests/AwakeTests.xctest/Contents/MacOS
swiftc -profile-generate -profile-coverage-mapping -module-name AwakeTests \
  -target arm64-apple-macosx26.0 -sdk "$(xcrun --show-sdk-path)" \
  -I .build-tests -L .build-tests -lAwakeCore \
  -I "$PLATFORM/usr/lib" -F "$PLATFORM/Library/Frameworks" -framework XCTest \
  -L "$PLATFORM/usr/lib" -lXCTestSwiftSupport \
  -Xlinker -bundle \
  -Xlinker -rpath -Xlinker "$PLATFORM/Library/Frameworks" \
  -Xlinker -rpath -Xlinker "$PLATFORM/usr/lib" \
  -Xlinker -rpath -Xlinker @loader_path/../../../ \
  -o .build-tests/AwakeTests.xctest/Contents/MacOS/AwakeTests \
  Tests/*.swift Tests/Fakes/*.swift
```
*(`-I $PLATFORM/usr/lib` is mandatory or `XCTAssert*` resolve to unusable C macros; the linker ad-hoc/linker-signs the bundle so no codesign step is needed.)*

**Step 2b — write the Info.plist the bundle requires (C7, reproduced hard failure without it):**
```sh
cat > .build-tests/AwakeTests.xctest/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>AwakeTests</string>
  <key>CFBundleIdentifier</key><string>studio.ournature.AwakeTests</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
PLIST
```

**Step 3 — run with a unique profraw name:**
```sh
rm -rf .build-tests/cov && mkdir -p .build-tests/cov
LLVM_PROFILE_FILE=.build-tests/cov/awake-%p.profraw \
  xcrun xctest .build-tests/AwakeTests.xctest
```

**Step 4 — assert profraw exists, then merge (always via `xcrun`):**
```sh
ls .build-tests/cov/*.profraw >/dev/null 2>&1 || { echo "FAIL: no .profraw produced"; exit 1; }   # C-gap
xcrun llvm-profdata merge -sparse .build-tests/cov/*.profraw -o .build-tests/cov/awake.profdata
```

**Step 5 — export summary JSON pointed at the DYLIB:**
```sh
xcrun llvm-cov export .build-tests/libAwakeCore.dylib \
  -instr-profile=.build-tests/cov/awake.profdata \
  -ignore-filename-regex='(Tests/|CaffeinateEngine\.swift|SystemServices\.swift|PowerObserver\.swift|LoginItem\.swift|ReleaseChecker\.swift|Notifier\.swift|AwakeApp\.swift|.*View\.swift|AppViewModel\.swift)' \
  -summary-only > .build-tests/cov/cov.json
```
*(Primary exclusion = those files are never compiled into the dylib; the regex is belt-and-suspenders. Note the regex no longer matches a bare "View"/"Model" substring in arbitrary names — it anchors on `.*View\.swift` and the exact shim filenames, so a future logic file like `PreviewModel.swift` is **not** silently excluded, addressing the broad-regex gap. The `CoverageManifestTest` is the real guard.)*

**`scripts/coverage-gate.py`** (`THRESHOLD = 100.0`): `json.load`; if missing/empty `data[0].files` → `sys.exit(1)`; iterate files; FAIL unless `summary.regions.percent` **and** `lines.percent` **and** `functions.percent` are each `>= 100.0`; print per-file OK/FAIL; `sys.exit(1)` on any failure. REGION is primary (line% can read 100% while a branch is unexercised — reproduced).

### `justfile` recipes (primary runner, ADR-005)
```
default:        @just --list
build:          ./build.sh
release ver='': ./build.sh --release {{ if ver != '' { '--version ' + ver } else { '' } }}
test:           ./test.sh
lint:           swiftlint lint --strict Sources/ Tests/
fmt:            swift-format format --in-place --recursive Sources/ Tests/
fmt-check:      swift-format lint --strict --recursive Sources/ Tests/
coverage:
    #!/usr/bin/env bash
    set -euo pipefail
    ./test.sh --coverage
    python3 scripts/coverage-gate.py .build-tests/cov/cov.json
check: lint fmt-check test coverage
dev:            ./build.sh && open ./build/Awake.app
install:        cp -R ./build/Awake.app /Applications/
clean:          rm -rf .build-tests build
setup:          command -v just >/dev/null || brew install just; brew bundle; lefthook install
```
`Brewfile`: `swiftlint`, `swift-format`, `lefthook`, `just`. `lefthook.yml`: pre-commit `just fmt` (stage_fixed) + `just lint` (globbed `*.swift`); pre-push `just check` (the 100% gate runs locally first). Thin `Makefile` mirror delegates to `build.sh`/`test.sh`.

### CI job (`.github/workflows/ci.yml`, single `check` job on `macos-26`)
```yaml
on: { push: { branches: [main] }, pull_request: { branches: [main] } }
concurrency: { group: ci-${{ github.ref }}, cancel-in-progress: true }
jobs:
  check:
    runs-on: macos-26
    steps:
      - uses: actions/checkout@v4
      - uses: extractions/setup-just@v4
        with: { just-version: 1.46.0 }
      - uses: actions/cache@v4
        with:
          path: |
            ~/Library/Caches/Homebrew
            /opt/homebrew/Cellar/swiftlint
            /opt/homebrew/Cellar/swift-format
          key: brew-${{ runner.os }}-${{ hashFiles('Brewfile') }}
          restore-keys: brew-${{ runner.os }}-
      - run: brew bundle
      - run: just lint
      - run: just fmt-check
      - run: just coverage   # runs tests AND enforces hard 100% region/line/func gate
      - run: just build      # verifies release-shape compile (all files, -O)
```
Coverage is **not** a separate job (it's a few `llvm-cov` lines on the test path; a separate job would re-run the whole compile+xctest). The macos-26 runner ships the Xcode toolchain so `xcrun llvm-cov`/`llvm-profdata` need zero extra setup; the linker ad-hoc-signs the bundle so no keychain/secrets are required for `check`. **Release** (`release.yml` on `v*` tags): universal lipo arm64+x86_64 → codesign `--options runtime` + notarytool `--wait` + staple → GitHub Release with `Awake-<version>.zip` + stable `Awake-universal.zip`. **Pages** (`pages.yml`): deploy `docs/` (landing + screenshots + **clamshell limitation note** + cask install) on push to main.

---

## 8. Open Decisions for human sign-off

| Decision | Either / Or | Recommended default | Consequence of each |
|---|---|---|---|
| **App name & identity** | `Awake` / `Awake!` / `KeepUp` / `NoDoze` | **`Awake`** | Fixes the menu-bar glyph (`cup.and.saucer` / `…fill`), the cask name, and notarization identity. A later rename touches bundle id, cask, URL scheme name, and Releases path — choose now. |
| **Bundle id & URL scheme host** | `studio.ournature.awake` + `awake://` / `com.alexnodeland.awake` + scheme | **`studio.ournature.awake`, `awake://`** (matches `alex@ournature.studio`) | Permanent; feeds `CFBundleURLName`, the cask, and the notarization identity. The org-based id couples identity to `alexnodeland` instead of the studio. |
| **Repo & distribution path** | `alexnodeland/awake` + `Casks/awake.rb` in `alexnodeland/homebrew-tap` / a studio org repo | **`alexnodeland/awake`** (StatusBar precedent) | Sets the Releases API URL and cask `url`. A studio-org repo would be cleaner branding but diverges from the StatusBar precedent and the existing tap. |
| **Minimum macOS version** | `26.0` / `15` / `14` | **`26.0`** | `26.0` gets Liquid Glass `.glassEffect`, matches the `macos-26` CI runner, and keeps the test dylib thin arm64 (no `-arch` juggling for llvm-cov). A lower floor widens reach but **costs the glass look** and forces fallbacks + a multi-arch coverage story. |
| **UI style** | Liquid Glass popover (`MenuBarExtra(.window)` + right-click NSMenu) / plain `MenuBarExtra(.menu)` | **Liquid Glass popover** | The popover enables the live `TimelineView` countdown and matches StatusBar; it depends on the private `statusItem` KVC key (battle-tested, lazy-retry mitigated). `.menu` is simpler but **cannot live-update** the countdown. |
| **Caffeinated-parity framing** | "fully-featured Caffeinated alternative" / "a free menu-bar caffeinate (idle-sleep)" | **"free menu-bar caffeinate"** until hotkey + triggers land (C12) | Honest framing avoids a credibility hit since clamshell-on-battery is impossible with caffeinate. The bolder claim invites "it sleeps when I close the lid" bug reports. |
| **Default duration on bare toggle / `awake://start` (no minutes)** | Indefinite / last-used preset / 1 hour | **Indefinite** | Least surprising for a "keep awake" click. Last-used-preset is a clean v1.x enhancement (already have `restore-last-session` persistence). |
| **Default assertion set** | `-d -i` (screen-on) / `-i` (screen may dim) | **`-d -i`** | Screen-on matches the "keep awake" mental model; dimming is opt-in. `-i`-only (KeepingYouAwake's default) surprises users by letting the display sleep. `-s` is **never** a default (AC-only, inert on battery — verified). |

---

**Status: ready to expand into the RFC + 15 ADR files.** Every "high"/"critical" critique (sleep-drift, start-failure, Info.plist, handoff gap, hollow-coverage-of-risky-surface) is resolved by the monotonic clock + `SystemPowerObserving` port + `TransitionPlanner` effect-plan + spawn-before-kill handoff + start-confirmation, and every "medium"/"low" item (clamp, hysteresis, formatter, route edge-cases, async, clamshell framing, login-item visibility) has a concrete home in an in-coverage logic file with dedicated BDD scenarios.