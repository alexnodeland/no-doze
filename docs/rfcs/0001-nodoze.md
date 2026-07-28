# RFC 0001 — NoDoze

> An open-source macOS menu-bar app that keeps a Mac awake for a preset duration or indefinitely by wrapping the native `/usr/bin/caffeinate` command.

| Field | Value |
|---|---|
| **RFC** | 0001 |
| **Title** | NoDoze — a free menu-bar caffeinate |
| **Status** | Accepted |
| **Author** | alexnodeland |
| **Created** | 2026-06-05 |
| **Product name** | NoDoze |
| **Bundle identifier** | `com.alexnodeland.nodoze` |
| **URL scheme** | `nodoze://` |
| **Repository** | `alexnodeland/no-doze` |
| **Distribution** | Homebrew cask `no-doze` in `alexnodeland/homebrew-tap`; signed + notarized GitHub Release |
| **Minimum macOS** | 26.0 (Liquid Glass) |
| **Supersedes** | — |
| **Related** | ADR 0001–0015 (see [§13](#13-adr-index)); reference app: [StatusBar](https://github.com/alexnodeland/StatusBar) |

---

## 1. Summary

NoDoze is a `LSUIElement` (menu-bar-only, no Dock icon) macOS app. Clicking its menu-bar item opens a popover where the user can keep the Mac awake **indefinitely** or for a **preset / custom duration**, with a **live countdown**, an **extend** control, and a one-click **stop**. It launches at login, follows light/dark appearance, and turns itself off when the battery runs low. Under the hood it spawns `/usr/bin/caffeinate` and manages that subprocess's lifetime with three hard guarantees: **crash-safety** (no orphaned assertion ever keeps a Mac awake after NoDoze dies), **sleep-survival** (the countdown stays correct across real system sleep and wall-clock jumps), and **start-confirmation** (the UI never shows "awake" unless a power assertion is genuinely held).

The project mirrors the **StatusBar** reference standard — a pure `swiftc` build (no Swift Package Manager, no Xcode project), `swift-format` + SwiftLint, signed/notarized universal-binary releases, a docs site on GitHub Pages, and a Homebrew cask — with **two deliberate deltas**: the primary command runner is a **`justfile`** (StatusBar uses a `Makefile`, which we keep as a thin mirror), and CI enforces a **hard 100% coverage gate** on the logic layer.

This RFC is the ground truth. Each architectural decision is recorded as an ADR; each behaviour is recorded as a Gherkin acceptance scenario that maps 1:1 to an XCTest case. Implementation follows behaviour-driven and test-driven development against these artifacts.

---

## 2. Motivation

The paid app **Caffeinated** and the broader "anti-sleep" category (Amphetamine, KeepingYouAwake, Caffeine, Theine, Lungo, Owly) all exist to solve one problem: macOS aggressively sleeps the display and idles the system, which is unwanted during downloads, presentations, builds, remote sessions, or media playback. Apple ships the tool to fix this — `caffeinate(8)` — but it is a command-line utility with no UI, no timer, no menu-bar affordance, and a dangerous failure mode (a spawned `caffeinate` that outlives its parent keeps the Mac awake forever).

There is room for a **free, open-source, rigorously-tested** alternative that:

1. Gives `caffeinate` a first-class menu-bar UI with presets, a custom duration, and a live countdown.
2. Is **safe by construction** — it can never leak a power assertion, never drift its timer across sleep, and never lie about whether the Mac is actually being kept awake.
3. Is **honest** about what `caffeinate` can and cannot do (notably: it cannot keep a Mac awake with the lid closed on battery — see [§6.4](#64-honesty-about-caffeinate-limitations)).
4. Reaches a professional engineering bar: 100% logic coverage, full CI, reproducible signed releases, Homebrew distribution, and living documentation.

### 2.1 Goals

- **G1** — Keep the Mac awake for a preset duration, a custom duration, or indefinitely, controlled from the menu bar.
- **G2** — Correct, drift-free countdown that survives system sleep and wall-clock changes.
- **G3** — Zero possibility of an orphaned `caffeinate` assertion after NoDoze exits or crashes.
- **G4** — Never display "awake" unless a power assertion is confirmed held.
- **G5** — 100% region/line/function coverage of the logic layer, enforced in CI.
- **G6** — Match the StatusBar quality bar: `justfile`, lint/format, signed+notarized release, docs site, Homebrew cask, contributor docs.
- **G7** — Be honest about limitations; never claim parity NoDoze cannot deliver.

### 2.2 Non-goals (v1)

- **NG1** — Global keyboard hotkey (requires Accessibility + a Carbon/CGEvent loop that is inherently untestable in a headless `xctest` run; deferred to v2 — [ADR 0015](../adr/0015-honest-caffeinated-parity-framing.md)).
- **NG2** — Automatic "triggers" (activate while an app runs / on a Wi-Fi SSID / when an external display is connected / on CPU load) — Amphetamine's signature feature; v2.
- **NG3** — Keeping a Mac awake with the **lid closed on battery** — impossible with `caffeinate` (only AC power + `-s` defers lid-close sleep). Stated plainly, not faked.
- **NG4** — Sandboxing / Mac App Store distribution (spawning `/usr/bin/caffeinate` and using `SMAppService` outside the MAS is simpler unsandboxed; matches StatusBar).
- **NG5** — In-app Sparkle auto-update (the update *checker* ships in v1; in-app install is a v2 hook).

---

## 3. Background: how `caffeinate` works

`caffeinate(8)` creates IOKit power-management assertions and holds them until it exits.

```
caffeinate [-disu] [-m] [-t timeout] [-w pid] [utility [args...]]
```

| Flag | Assertion | Notes |
|---|---|---|
| `-d` | `PreventUserIdleDisplaySleep` | Keeps the display on. Implies the system cannot idle-sleep while the display is forced on. |
| `-i` | `PreventUserIdleSystemSleep` | Keeps the **system** awake, but the **display may dim/sleep**, and the system may still sleep on lid-close or critical battery. |
| `-m` | `PreventDiskIdle` | Keeps disks spun up. Niche; battery cost. Deferred. |
| `-s` | `PreventSystemSleep` | Stronger; **valid only on AC power** (inert on battery — verified). Enables "stay awake with lid closed" on AC. |
| `-u` | declare user active | Turns the display on; defaults to a 5 s timeout if no `-t`. Deferred. |
| `-t <sec>` | timeout | Assertion is dropped after `<sec>` seconds. |
| `-w <pid>` | wait-for-pid | Holds the assertion until `<pid>` exits, then releases and exits. |

Three behaviours were verified empirically on macOS 26.5 (Darwin 25.5.0) during design and are load-bearing:

1. **Orphan hazard (the central problem).** A spawned `caffeinate` survives its parent being `kill -9`'d: it is reparented to `launchd` (PPID 1) and keeps asserting **forever**. A naive wrapper that crashes leaves the Mac awake until the next reboot.
2. **`-w <pid>` is the self-heal.** `caffeinate -d -i -w <appPID>` works **without** a utility argument, does not block the foreground, and auto-releases + exits ~1–2 s after `<appPID>` dies. `pmset -g assertions` shows `caffeinate asserting on behalf of Process ID <appPID>`. **Caveat:** if `<pid>` does not exist at launch, caffeinate exits *immediately* with no assertion — so we always pass our own **live** PID, read at spawn.
3. **`-t` and `-w` compose as logical OR.** `caffeinate -i -t 3 -w <livePID>` exits at ~3 s (timeout honoured) **and** would also exit early if the watched PID died — whichever comes first. The man page's "`-t` is not used when a utility is invoked" does **not** apply to `-w`.

A fourth, subtler fact shaped the timing design: under the default `-d -i` (idle-class assertions, not `-s`), a Mac **can still sleep** (lid close on battery, forced sleep). When it sleeps, our process is frozen and the kernel's `-t` countdown pauses with it — but **wall-clock time advances**. Therefore `-t` alone drifts across sleep and cannot be the source of truth for "time remaining" ([§5.3](#53-timing-monotonic-authoritative-wall-clock-display)).

The canonical open-source analog, **KeepingYouAwake**, uses exactly the pattern we adopt: `NSTask` → `/usr/bin/caffeinate` with `[-i | -di]`, optional `[-t N]`, **always** `[-w ownPID]`, a `terminationHandler` to sync the UI, and `terminate()` (SIGTERM) to stop early. `NSTask` is `Foundation.Process`, so this maps 1:1 to Swift.

---

## 4. Architecture

### 4.1 Thesis: a hexagonal core with a pure transition planner

Every decision in NoDoze lives in **pure, synchronous, deterministic** Swift. Every impure dependency (spawning a process, reading a clock, arming a timer, touching `SMAppService`, hitting the network, posting a notification, observing power events) is a **port** (a protocol). Real implementations of those ports are **thin "shims"**; tests use **fakes**.

The keystone is the **`TransitionPlanner`**: a pure function

```
plan(state: AwakeState, event: Event, now: MonoInstant) -> [Effect]
```

Instead of the controller imperatively calling ports in some hand-written order, the planner maps a `(state, event, now)` triple to an **ordered list of `Effect`s**. The `SessionController` is a thin applier that hands those effects to the ports; the shims are **literal interpreters with zero branches**. This pulls the genuinely risky logic — spawn ordering, the spawn-before-kill handoff, callback de-duplication, start-failure handling, and sleep/wake reconciliation — **into** the 100%-covered core, instead of leaving it buried in untestable I/O code (the central fix from adversarial review).

### 4.2 The nine ports

| Port | Responsibility | Real shim | Fake |
|---|---|---|---|
| `SleepPreventing` | start `caffeinate` (returns `Bool` = confirmed live), `stop()`, `terminationHandler` | `CaffeinateEngine` (`Process`) | `FakeEngine` (records argv; can simulate immediate-exit / external termination) |
| `MonotonicClock` | `nowMono() -> MonoInstant` (`mach_continuous_time`, advances across sleep) **and** `wallNow() -> Date` (display only) | `SystemMonotonicClock` | `FakeClock` (mono + wall settable independently) |
| `Scheduler` | cancellable one-shot / periodic timer → `Cancellable` | `TimerScheduler` | `FakeScheduler` (fires synchronously, reports cancellation) |
| `PIDProviding` | `currentPID: Int32` (read live at spawn) | `SystemPIDProvider` | `FakePID` |
| `LoginItemControlling` | `status`; `register()` / `unregister()` `throws` | `LoginItem` (`SMAppService`) | `FakeLoginItem` (can throw) |
| `ReleaseChecking` | `fetchLatest() async throws -> GitHubRelease` (the **only** async port; never in coverage) | `ReleaseChecker` (`URLSession`) | `FakeReleaseChecker` |
| `SystemPowerObserving` | emits `.willSleep` / `.didWake` / `.lowPower(BatterySnapshot)` | `PowerObserver` (`NSWorkspace` + IOKit) | `FakePowerObserver` |
| `KeyValueStore` | settings get/set | `UserDefaultsStore` | `FakeKeyValueStore` |
| `Notifying` | fire / cancel an expiry notification by epoch | `Notifier` (`UNUserNotificationCenter`) | `FakeNotifier` |

### 4.3 The coverage boundary

```
   IN COVERAGE (hard 100% region/line/function gate; compiled into libNoDozeCore.dylib)
   ┌──────────────────────────────────────────────────────────────────────────┐
   │  LOGIC CORE — pure value types + deterministic functions + the planner     │
   │                                                                            │
   │  TransitionPlanner.swift   (state,event,now) -> [Effect]            ★core   │
   │  SessionController.swift    applies [Effect] via ports; epoch dedup,        │
   │                             clamp, start-confirmation, reconciliation wiring│
   │  AwakeState.swift           AwakeState / AwakeMode / MonoInstant / Effect   │
   │  CaffeinateArguments.swift  pure argv builder + AssertionFlags             │
   │  Duration.swift             clamp(<=0 -> nil), add, cap                     │
   │  DurationFormatter.swift    defensive mm:ss / h:mm:ss, coarse label         │
   │  AwakeRoute.swift           parse(URL) -> Route ; effect(for:) -> RouteEffect│
   │  Settings.swift             model + migration over KeyValueStore            │
   │  LoginItemStatus.swift      raw status -> (isEnabled, needsApproval, …)     │
   │  UpdateCheck.swift          pickUpdate(current, release) — synchronous      │
   │  BatteryPolicy.swift        hysteresis auto-off decision                    │
   │  Ports.swift                the 9 port protocols + Cancellable + enums      │
   └───────────────▲────────────────────────────────────────▲───────────────────┘
                   │ conforms to ports                       │ conforms to ports
   ────────────────┼─────────────────────────────────────────┼────────────────────
   EXCLUDED from the gate (compiled into the release app, NEVER into the dylib)
   ┌───────────────┴──────────────────────┐  ┌────────────────┴────────────────────┐
   │  IO-SHIMS (thin, zero-branch)         │  │  VIEW / ENTRY                        │
   │  CaffeinateEngine.swift               │  │  NoDozeApp.swift   @main + comp. root│
   │  SystemServices.swift                 │  │  AppViewModel.swift  Observable bridge│
   │  PowerObserver.swift                  │  │  MenuBarLabelView.swift              │
   │  LoginItem.swift                      │  │  PopoverView.swift   (.glassEffect)  │
   │  ReleaseChecker.swift                 │  │  SettingsView.swift                  │
   │  Notifier.swift                       │  └──────────────────────────────────────┘
   └───────────────────────────────────────┘
```

**Boundary rule.** A file is in-coverage **iff** it makes **zero** direct calls to `Process` / `SMAppService` / `URLSession` / `UN*` / IOKit / `NSWorkspace` / `Timer` / `Date()` / `UserDefaults`, and contains **zero** SwiftUI/AppKit view bodies. **Shim-audit rule:** an io-shim may contain no branch with logic (`if` / `guard`-with-logic / `??` / multi-arm `switch`) — any such branch must be lifted into a tested pure function. `LoginItemStatus.resolve` and the `TransitionPlanner` exist precisely to honour this rule.

The release build (`build.sh`, `-O`, no coverage flags) compiles **all** files, so nothing is uncompiled in production. `CoverageManifestTests` pins the exact in-coverage file list so a file accidentally added to the dylib invocation cannot silently change the coverage denominator.

---

## 5. The session state machine

### 5.1 States

- **`idle`** — no `caffeinate` child, no timer armed. Menu-bar shows an empty cup (`cup.and.saucer`).
- **`awakeIndefinite(epoch)`** — `caffeinate` running with `<flags> -w <pid>` (no `-t`); no expiry timer; filled cup (`cup.and.saucer.fill`); no countdown.
- **`awakeUntil(deadlineMono, displayDeadline, epoch)`** — `caffeinate` running with `<flags> -t <remaining> -w <pid>`; a UI countdown timer armed; filled cup + countdown.

`epoch` is a monotonically-incrementing `UInt64` session id and is the **de-duplication key**. Every callback (timer expiry, engine termination, scheduled notification) carries the epoch it was created under and is **ignored if it no longer matches the current epoch**. This makes "the timer fired" and "the engine exited" for the same session collapse to a single end-of-session, exactly once.

### 5.2 Events

`activate(.indefinite)` · `activate(.timed(seconds))` · `deactivate()` · `extend(by:)` · `tick()` · `schedulerExpired(epoch)` · `engineTerminated(epoch)` · `engineFailedToStart(epoch)` · `lowPower(BatterySnapshot)` · `toggle()` · `didWake()` · `willSleep()` · `quit()`

### 5.3 Timing: monotonic-authoritative, wall-clock-display

- **Remaining-duration math uses `MonoInstant` from `mach_continuous_time`**, which **advances during system sleep** and is **immune** to NTP / DST / manual clock changes: `remaining = max(0, deadlineMono − clock.nowMono())`.
- A `displayDeadline: Date` is stored **only** so the popover can render an absolute "until 3:45 PM". It is **never** used for any expiry decision.
- `caffeinate`'s `-t` receives the integer remaining at spawn, so the kernel timer and our monotonic timer agree **while the Mac is awake**. Across a real sleep they diverge (process frozen → `-t` pauses; monotonic advances), so on **`.didWake`** the controller **reconciles**: recompute `remaining`; if `≤ 0` it expires now, otherwise it **respawns** `caffeinate` with the corrected `-t` (via the handoff in [§5.5](#55-the-four-guarantees)).

> **Rejected alternatives.** *Interval-only countdown (no `Date`)* loses the "expires at HH:MM" display and a stable anchor for restore-last-session. *Wall-clock `Date` authoritative* breaks on NTP/DST jumps. Monotonic-authoritative + wall-clock-display is the only option satisfying both sleep-survival and clock-jump-immunity. ([ADR 0002](../adr/0002-monotonic-authoritative-timing.md))

### 5.4 Full transition table

| Current state | Event | Next state | Effects (ordered) |
|---|---|---|---|
| `idle` | `activate(.indefinite)` | `awakeIndefinite(e)` | `spawn(flags+[-w pid], e)`; commit on confirm; on fail → `idle` |
| `idle` | `activate(.timed s)`, `s>0` | `awakeUntil(now+s, e)` | `spawn(flags+[-t s,-w pid], e)`, `armScheduler(s,e)`, `scheduleNotification(s,e)` |
| `idle` | `activate(.timed s)`, `s<=0` | `idle` | `[]` (clamp no-op) |
| `idle` | `toggle()` | activate last preset | as the matching `activate` |
| `idle` | `engineTerminated`/`engineFailedToStart`/`schedulerExpired(any)` | `idle` | `[]` (stale epoch ignored) |
| `awakeIndefinite(e)` | `activate(.timed s>0)` | `awakeUntil(now+s, e+1)` | `spawnNew(timed, e+1)`, `confirmStart`, `stopOld(e)`, `armScheduler`, `scheduleNotification` |
| `awakeIndefinite(e)` | `activate(.indefinite)` (re-tap) | `awakeIndefinite(e)` | `[]` (debounced no-op) |
| `awakeIndefinite(e)` | `extend(by:_)` | `awakeIndefinite(e)` | `[]` (documented no-op; old engine untouched — asserted) |
| `awakeIndefinite(e)` | `deactivate()` / `toggle()` | `idle` | `nilHandler(e)`, `stop(e)` |
| `awakeIndefinite(e)` | `engineTerminated(e)` | `idle` | `syncIdle` (external kill; authoritative) |
| `awakeIndefinite(e)` | `lowPower(snap)` if `BatteryPolicy.shouldAutoOff` | `idle` | `nilHandler(e)`, `stop(e)`, `notifyAutoOff` |
| `awakeIndefinite(e)` | `didWake()` | `awakeIndefinite(e)` | `[]` (no reconciliation needed) |
| `awakeUntil(d,e)` | `tick()` | `awakeUntil(d,e)` | `publishRemaining` (no state change) |
| `awakeUntil(d,e)` | `extend(by: s>0)` (debounced) | `awakeUntil(d+s, e+1)` | `newRem=(d−now)+s`; `spawnNew(-t newRem, e+1)`, `confirmStart`, `stopOld(e)`, `reArmScheduler`, `cancelNotification(e)`, `scheduleNotification(newRem,e+1)` |
| `awakeUntil(d,e)` | `extend(by: s<=0)` | `awakeUntil(d,e)` | `[]` (clamp no-op) |
| `awakeUntil(d,e)` | `activate(.indefinite)` | `awakeIndefinite(e+1)` | `spawnNew(indef,e+1)`, `confirmStart`, `stopOld(e)`, `cancelScheduler(e)`, `cancelNotification(e)` |
| `awakeUntil(d,e)` | `activate(.timed s>0)` (re-activate) | `awakeUntil(now+s, e+1)` | handoff spawn-before-kill + re-arm + reschedule |
| `awakeUntil(d,e)` | `deactivate()` / `toggle()` | `idle` | `nilHandler(e)`, `cancelScheduler(e)`, `stop(e)`, `cancelNotification(e)` |
| `awakeUntil(d,e)` | `schedulerExpired(e)` | `idle` | `nilHandler(e)`, `stop(e)`, `fireEnded(e)` (epoch-guarded; once) |
| `awakeUntil(d,e)` | `engineTerminated(e)` | `idle` | `cancelScheduler(e)`, `syncIdle`, `fireEnded(e)` (deduped vs `schedulerExpired`) |
| `awakeUntil(d,e)` | `engineFailedToStart(e)` | `idle` | `cancelScheduler(e)`, `cancelNotification(e)`, `surfaceError` (never show awake) |
| `awakeUntil(d,e)` | `lowPower(snap)` if auto-off | `idle` | `nilHandler(e)`, `cancelScheduler(e)`, `stop(e)`, `cancelNotification(e)`, `notifyAutoOff` |
| `awakeUntil(d,e)` | `didWake()` | `awakeUntil(reconciled, e+1)` or `idle` | `rem=max(0,d−nowMono)`; if `0` → `nilHandler(e)`,`stop(e)`,`fireEnded(e)` → `idle`; else `spawnNew(-t rem,e+1)`,`confirmStart`,`stopOld(e)`,`reArmScheduler(rem,e+1)` |
| any active | `willSleep()` | unchanged | `[]` (monotonic survives — documented) |
| any | `quit()` | `idle` | `nilHandler(cur)`, `stop(cur)`; then app terminates; `-w pid` is the backstop |

### 5.5 The four guarantees

1. **Crash-safety (`-w <pid>`).** Every `spawn` argv ends with `-w <ProcessInfo.processInfo.processIdentifier>`, read **live at spawn** (never cached). If NoDoze crashes or is force-quit, the kernel auto-releases the assertion ~1–2 s after our PID dies. ([ADR 0001](../adr/0001-caffeinate-subprocess-with-w-selfheal.md))
2. **Explicit termination.** The `terminationHandler` is **nil'd before** any deliberate `stop()` / SIGTERM, so a deliberate kill never produces a spurious `engineTerminated`. A handler that *does* fire (external kill, kernel `-t`) is authoritative and collapses to `idle`.
3. **Dedup / single-process.** The `epoch` guard makes `schedulerExpired(e)` + `engineTerminated(e)` for one session fire end-of-session exactly once. The **spawn-before-kill handoff** keeps at most one owned child and leaves **no zero-assertion window**; `engineFailedToStart` ensures we never commit to `awake*` without a confirmed live child. ([ADR 0012](../adr/0012-transition-planner-effect-plan.md), [ADR 0013](../adr/0013-spawn-before-kill-handoff.md))
4. **Cleanup-on-quit.** `quit()` nils the handler and `stop()`s the current child before `NSApp.terminate`; `-w pid` is the backstop for the crash path.

---

## 6. Feature specification

### 6.1 v1 (ships)

| # | Feature | Notes |
|---|---|---|
| F1 | On/off **toggle** | Left-click popover; right-click menu; `nodoze://toggle`. Bare toggle activates **indefinite** (chosen default). |
| F2 | **Quick durations** | Defaults 5 / 10 / 15 / 30 min, 1 / 2 / 4 hr. Fixed in v1; user-editable since v0.3.1 (`Settings.presetMinutes`, normalized on read and write). |
| F3 | **Custom duration** | Minutes input; clamped `> 0`. |
| F4 | **Indefinite** mode | No `-t`; runs until stopped / battery / quit. |
| F5 | **Live countdown** | `mm:ss` / `h:mm:ss` in the popover via `TimelineView(.periodic)`; coarse `9m` in the menu bar, throttled. |
| F6 | **Extend / add time** | Spawn-before-kill handoff; debounced (250 ms). |
| F7 | **Allow display sleep** toggle | Drops `-d` → `-i` only (system awake, screen may dim). |
| F8 | **Keep awake with lid closed (AC-only)** toggle | Adds `-s`; explicitly labelled "AC power only". |
| F9 | **Launch at login** | `SMAppService.mainApp`; `.notFound` → "move to /Applications" guidance. |
| F10 | **Low-battery auto-off** | `BatteryPolicy` with hysteresis (auto-off at `≤ low%`, re-arm only above `low% + margin`). |
| F11 | **Sleep/wake survival** | Monotonic clock + `SystemPowerObserving` reconciliation. |
| F12 | **Start-failure safety** | Never show "awake" without a confirmed assertion. |
| F13 | **`nodoze://` URL scheme** | `start?minutes=N`, `start` (indefinite), `stop`, `toggle`, `extend?minutes=N`; minutes clamped. |
| F14 | **Expiry notification** | Fires exactly once via epoch dedup; optional (setting). |
| F15 | **Restore last session / activate on launch** | Persisted; pure logic. |
| F16 | **Appearance** | Follow system / Light / Dark (`preferredColorScheme` on popover + settings). |
| F17 | **Quit** | Cleans up the child first. |
| F18 | **Update check** | GitHub Releases API, daily; "Check for Updates" button. Decision logic is synchronous + tested. |

### 6.2 Default behaviours (signed off)

- **Bare toggle / `nodoze://start` (no minutes)** → **Indefinite** (least surprising for a "keep awake" click).
- **Default assertion set** → **`-d -i`** (screen-on). "Allow display sleep" is opt-in; `-s` is **never** a default (AC-only, inert on battery).

### 6.3 Shipped in v0.2

- **Global toggle hotkey** (⌃⌥D) — pure `Hotkey` + Carbon shim ([ADR 0017](../adr/0017-global-hotkey.md)).
- **Automatic triggers** — keep awake while a watched app runs or an external display is connected, via a pure `TriggerPolicy` + `TriggerCoordinator` (manual-vs-trigger suppression) + `AppMonitor`/`DisplayMonitor` shims ([ADR 0016](../adr/0016-trigger-coordinator-model.md)).
- **Advanced disk-idle flag** (`-m`) — opt-in in Settings ([ADR 0003](../adr/0003-assertion-flag-defaults.md)).
- Wired the v1 loose ends: notification authorization on launch, restore-last-session / activate-on-launch, and the auto update check.

### 6.4 Shipped in v0.3

- **In-app updates** — daily auto-checks + on launch, a notification when an update is
  found, and a one-click **"Update & Relaunch"** that downloads, strips quarantine, swaps
  the bundle, and relaunches (works for the ad-hoc build because the app is unsandboxed).
  Opt-in "install automatically". Scheduling is the pure `UpdateSchedule.isCheckDue`;
  the install is an excluded shim ([ADR 0018](../adr/0018-in-app-updates.md)).

### 6.5 Roadmap (still deferred)

Wi-Fi SSID & CPU-load triggers · fast-user-switch & screen-lock deactivation · `-u` "turn display on" · a hotkey-recorder + user-editable preset list · **Sparkle** signed/background updates (once notarization secrets exist).

### 6.6 Honesty about `caffeinate` limitations

The README headline is **"NoDoze — a free menu-bar caffeinate"**, *not* "fully-featured Caffeinated alternative", until hotkey + triggers land. The **lid-closed-on-battery limitation is stated in the first paragraph** of the README and on the docs site: with the lid closed on battery, no `caffeinate` flag can keep the Mac awake; the AC-only `-s` toggle is the honest best-effort. ([ADR 0015](../adr/0015-honest-caffeinated-parity-framing.md))

---

## 7. Acceptance criteria

Acceptance criteria are expressed as Gherkin scenarios in [`docs/acceptance/`](../acceptance/) and map 1:1 to XCTest cases (traceability in [`docs/acceptance/traceability.md`](../acceptance/traceability.md)). The normative list:

### AC-1 Activation (timed)
- **Given** the app is `idle` with `pid 4242` **When** the user activates a 30-minute preset **Then** `caffeinate` is spawned with argv `['-d','-i','-t','1800','-w','4242']`, a countdown timer is armed for 1800 s, and an expiry notification is scheduled.
- **Given** an `idle` app **When** `activate(.timed(0))` (or a custom `0` / negative) **Then** nothing is spawned, the app stays `idle`, and no notification is scheduled.

### AC-2 Activation (indefinite)
- **Given** an `idle` app **When** the user activates Indefinite **Then** `caffeinate` is spawned with `['-d','-i','-w','4242']` (no `-t`), no countdown timer is armed, and the menu-bar cup fills.

### AC-3 Start confirmation
- **Given** the engine exits immediately at spawn (e.g. transient failure) **When** activation is attempted **Then** the app remains `idle`, surfaces an error, and the menu bar never shows "awake".

### AC-4 Deactivation
- **Given** an active session **When** the user stops it **Then** the engine's `terminationHandler` is nil'd, the engine is SIGTERM'd, the countdown timer and notification are cancelled, and the app returns to `idle`.

### AC-5 Extend
- **Given** `awakeUntil` with 500 s remaining **When** the user extends by 5 minutes **Then** a new `caffeinate` is spawned with `-t 800`, confirmed alive, the old one is then SIGTERM'd (no zero-assertion gap), the timer re-arms to 800 s, and the notification reschedules.
- **Given** `awakeIndefinite` **When** extend is invoked **Then** it is a documented no-op (the running engine is untouched).

### AC-6 Expiry (exactly once)
- **Given** `awakeUntil` **When** the scheduler fires **and** the engine then terminates (same epoch) **Then** end-of-session fires exactly once and the app is `idle`.

### AC-7 Sleep/wake survival
- **Given** `awakeUntil` with 200 s monotonic-remaining **When** `didWake()` arrives **Then** `caffeinate` respawns with a corrected `-t` of 200 and the timer re-arms.
- **Given** `awakeUntil` whose monotonic-remaining reached 0 during sleep **When** `didWake()` arrives **Then** the session ends once and the app is `idle`.

### AC-8 Crash-safety
- Every spawn argv ends with `-w <live PID>`; on app death the assertion auto-releases (guaranteed by construction; argv asserted in tests, behaviour documented from the empirical verification).

### AC-9 Launch at login
- Toggling "Launch at login" registers/unregisters via the port; a thrown error reverts the toggle; `.requiresApproval` surfaces a System-Settings hint; `.notFound` surfaces "move to /Applications".

### AC-10 Low-battery auto-off (hysteresis)
- At `19%` not charging with `low=20` → auto-off; at `15%` charging → no auto-off; after an auto-off at 19%, re-arming requires rising above `low + margin` (e.g. 25%), so 21% does not re-enable.

### AC-11 URL scheme
- `nodoze://start?minutes=30` → start 30; `nodoze://start` → indefinite; `nodoze://stop`/`toggle`/`extend?minutes=15` → respective effects; `minutes=-5|0|abc|<overflow>` → no-op via the shared clamp; a foreign scheme (`https://`, `caffeine://`) → ignored.

### AC-12 Countdown formatting
- `secondsToClock(541) == "09:01"`, `(7325) == "2:02:05"`, `(0) == "00:00"`, `(-5) == "00:00"` (negative clamp), 3-digit-hour path covered; `coarseRemainingLabel(541) == "9m"`.

### AC-13 Appearance
- Appearance setting round-trips Light/Dark/System through the store; default is System.

### AC-14 Update check (synchronous)
- `1.0.0` vs release `v1.1.0` with a `.zip` asset → update available with a download URL; equal/older → none; leading-`v` stripped before compare; a newer version with no `.zip` asset → no download URL.

### AC-15 Coverage gate
- `just coverage` produces a per-file region/line/function report and **fails** if any in-coverage file is below 100%, or if no `.profraw` was produced, or if the in-coverage manifest drifts.

---

## 8. Coverage strategy

Coverage is enforced by instrumenting **only the logic files** into `libNoDozeCore.dylib`, running the XCTest bundle against it, and asserting per-file 100% via `llvm-cov`. ([ADR 0006](../adr/0006-hundred-percent-coverage-gate.md))

**Pipeline** (`test.sh --coverage`):

1. Compile the logic files listed in `logic-manifest.txt` with `-profile-generate -profile-coverage-mapping -enable-testing -emit-library -emit-module -module-name NoDozeCore` into `.build-tests/libNoDozeCore.dylib`. The coverage **map** lives in this dylib → `llvm-cov` is pointed here, not at the `.xctest`.
2. Compile `Tests/*.swift` + `Tests/Fakes/*.swift` into an instrumented `.xctest` bundle linking the dylib (`-I/-L .build-tests -lNoDozeCore`, XCTest framework + `-lXCTestSwiftSupport`, `-Xlinker -bundle`, rpaths). `-I "$PLATFORM/usr/lib"` is mandatory or `XCTAssert*` macros do not resolve.
3. **Write `Contents/Info.plist`** into the bundle (a `swiftc`-built `.xctest` has none, and `xcrun xctest` fails with a misleading "executable couldn't be located" without it).
4. Run with `LLVM_PROFILE_FILE=.build-tests/cov/nodoze-%p.profraw xcrun xctest …`.
5. **Assert ≥ 1 `.profraw` exists**, then `xcrun llvm-profdata merge -sparse … -o awake.profdata`.
6. `xcrun llvm-cov export libNoDozeCore.dylib -instr-profile=… -ignore-filename-regex='(Tests/|CaffeinateEngine\.swift|SystemServices\.swift|PowerObserver\.swift|LoginItem\.swift|ReleaseChecker\.swift|Notifier\.swift|NoDozeApp\.swift|.*View\.swift|AppViewModel\.swift)' -summary-only > cov.json`. (Primary exclusion is that the shims are never compiled into the dylib; the regex is belt-and-suspenders and is anchored so a future logic file like `PreviewModel.swift` is **not** silently excluded.)
7. `scripts/coverage-gate.py cov.json` (`THRESHOLD = 100.0`): fail unless every file's **region**, **line**, and **function** percentages are each `100.0`; region is primary (line% can read 100 while a branch is unexercised).

**Honest exclusion statement.** The gate covers only the logic files listed in `logic-manifest.txt`. Excluded: `@main`, 4 SwiftUI views, the `AppViewModel` bridge, and 6 io-shims — because under `xcrun xctest` there is no headless event loop for SwiftUI/AppKit, and the shims perform real or environment-mutating syscalls (spawning `caffeinate` would literally keep the CI runner awake; `SMAppService` mutates real login state; `URLSession` hits the network). What makes 100% honest: **every decision that could live in a shim is lifted into a pure, in-coverage file** (`TransitionPlanner` for ordering/handoff/dedup/reconciliation/start-failure, `LoginItemStatus.resolve` for status mapping, `BatteryPolicy` for hysteresis, `AwakeRoute.effect` for dispatch). The shims are reduced to literal effect interpreters with zero branches, enforced by the shim-audit rule and `CoverageManifestTests`.

---

## 9. Build, tooling & CI/CD

- **Build** — pure `swiftc`; `build.sh` (dev arm64 / `--release` universal lipo / `--version`), no SPM, no Xcode project. ([ADR 0004](../adr/0004-pure-swiftc-build.md))
- **Command runner** — primary **`justfile`** (`build`, `release`, `test`, `coverage`, `lint`, `fmt`, `fmt-check`, `check`, `dev`, `install`, `clean`, `setup`); thin `Makefile` mirror for muscle memory. ([ADR 0005](../adr/0005-justfile-primary-runner.md))
- **Quality** — `swift-format` (4-space, 140 col) + SwiftLint `--strict`; `lefthook` (pre-commit `just fmt` + `just lint`; pre-push `just check` incl. the 100% gate); `.editorconfig`.
- **Brewfile** — `swiftlint`, `swift-format`, `lefthook`, `just`.
- **CI** (`ci.yml`, single `check` job on `macos-26`): checkout → `extractions/setup-just` → cache Homebrew → `brew bundle` → `just lint` → `just fmt-check` → `just coverage` (tests **and** the hard 100% gate) → `just build`. Coverage is not a separate job (it is a few `llvm-cov` lines on the test path). The runner's Xcode toolchain provides `xcrun llvm-cov`/`llvm-profdata` with zero extra setup; the linker ad-hoc-signs the bundle, so `check` needs no secrets.
- **Release** (`release.yml` on `v*` tags / `workflow_dispatch`): universal lipo (arm64 + x86_64) → codesign `--options runtime` → `notarytool --wait` → staple → GitHub Release with `NoDoze-<version>.zip` + stable `NoDoze-universal.zip`. Signing/notarization secrets are optional (ad-hoc fallback).
- **Pages** (`pages.yml` on push to `main` touching `docs/**`): deploy the `docs/` landing site (with the clamshell limitation note and the cask install command).

---

## 10. Distribution

- **Homebrew** — `Casks/no-doze.rb` in `alexnodeland/homebrew-tap`: `version :latest`, `sha256 :no_check`, `url ".../no-doze/releases/latest/download/NoDoze-universal.zip"`, `app "NoDoze.app"`, `zap trash` for `~/Library/Application Support/NoDoze` and the prefs plist. Install: `brew tap alexnodeland/tap && brew install --cask no-doze`. ([ADR 0011](../adr/0011-distribution-homebrew-cask.md))
- **Manual** — download `NoDoze-vX.Y.Z.zip` from Releases, drag to `/Applications`, `xattr -cr` if unsigned.
- **Identity** — `com.alexnodeland.nodoze`; `LSUIElement = true`; not sandboxed (`com.apple.security.app-sandbox = false`).

---

## 11. Risks & mitigations

| Risk | Mitigation |
|---|---|
| Orphaned `caffeinate` keeps Mac awake after a crash | `-w <live PID>` self-heal on every spawn (verified) |
| `-t` drifts across real sleep | Monotonic-authoritative timing + `didWake` reconcile + respawn |
| Spawn fails but UI shows "awake" | Engine `start -> Bool` start-confirmation; stay `idle` + surface error |
| Zero-assertion window on extend/re-activate | Spawn-before-kill handoff (confirm new before SIGTERM old) |
| Double end-of-session (timer + termination) | `epoch` de-duplication; end fires once |
| Battery threshold flapping | `BatteryPolicy` hysteresis (re-arm only above `low + margin`) |
| Naive timer formatter prints `00:-5` | Defensive `DurationFormatter` with a tested negative-clamp branch |
| `.xctest` from `swiftc` lacks `Info.plist` | `test.sh` writes the plist; gate asserts a `.profraw` exists |
| "100% coverage" hides untested risky surface | Risky decisions lifted into the pure planner; shim-audit + `CoverageManifestTests` |
| Over-claiming Caffeinated parity | Honest framing; clamshell limit in the README's first paragraph |
| Liquid Glass narrows reach (macOS 26 only) | Accepted trade-off (signed off); `LSMinimumSystemVersion 26.0` |

---

## 12. Rollout

1. **Planning** (this RFC + ADRs + acceptance features) — *done at acceptance.*
2. **Logic core, TDD to 100%** — `Ports`, `AwakeState`, `Duration`, `DurationFormatter`, `CaffeinateArguments`, `AwakeRoute`, `LoginItemStatus`, `UpdateCheck`, `BatteryPolicy`, `Settings`, `TransitionPlanner`, `SessionController` + `Fakes`.
3. **Shims** — `CaffeinateEngine`, `SystemServices`, `PowerObserver`, `LoginItem`, `ReleaseChecker`, `Notifier`.
4. **Views + `@main`** — `AppViewModel`, `MenuBarLabelView`, `PopoverView`, `SettingsView`, `NoDozeApp`.
5. **Green** — `just check` passes locally (lint + format + tests + 100% gate) and `just build` produces `build/NoDoze.app`.
6. **Distribution** — docs site, Homebrew cask, icon, first tagged release.

---

## 13. ADR index

| ADR | Title |
|---|---|
| [0001](../adr/0001-caffeinate-subprocess-with-w-selfheal.md) | Engine is a `caffeinate` subprocess with `-w <ownPID>` self-heal |
| [0002](../adr/0002-monotonic-authoritative-timing.md) | Monotonic-authoritative timing with sleep/wake reconciliation |
| [0003](../adr/0003-assertion-flag-defaults.md) | Assertion flags default `-d -i`; "allow display sleep" → `-i`; lid-closed (AC-only) → `+-s` |
| [0004](../adr/0004-pure-swiftc-build.md) | Pure `swiftc` build — no SPM, no Xcode project |
| [0005](../adr/0005-justfile-primary-runner.md) | `justfile` is the primary command runner (thin `Makefile` mirror) |
| [0006](../adr/0006-hundred-percent-coverage-gate.md) | Hard 100% coverage gate on the logic layer via `llvm-cov` |
| [0007](../adr/0007-menubarextra-window-plus-nsmenu.md) | `MenuBarExtra(.window)` popover + right-click `NSMenu` |
| [0008](../adr/0008-smappservice-login-item.md) | Launch-at-login via `SMAppService`; status mapping is pure |
| [0009](../adr/0009-url-scheme-v1.md) | `nodoze://` URL scheme ships in v1 |
| [0010](../adr/0010-target-macos-26-liquid-glass.md) | Target macOS 26 with Liquid Glass SwiftUI |
| [0011](../adr/0011-distribution-homebrew-cask.md) | Distribution via Homebrew cask in `alexnodeland/homebrew-tap` |
| [0012](../adr/0012-transition-planner-effect-plan.md) | Pure `TransitionPlanner` emits an `Effect` plan; shims are interpreters |
| [0013](../adr/0013-spawn-before-kill-handoff.md) | Spawn-before-kill handoff + start confirmation + debounce |
| [0014](../adr/0014-battery-auto-off-hysteresis.md) | Battery auto-off uses hysteresis |
| [0015](../adr/0015-honest-caffeinated-parity-framing.md) | Honest Caffeinated-parity scope & framing |
| [0016](../adr/0016-trigger-coordinator-model.md) | Automatic triggers via a pure TriggerCoordinator (v0.2) |
| [0017](../adr/0017-global-hotkey.md) | Global toggle hotkey via Carbon, with a pure Hotkey value (v0.2) |
| [0018](../adr/0018-in-app-updates.md) | In-app updates: detect, notify, assisted self-install (v0.3) |

---

## 14. Provenance

This RFC was derived from a research-and-design workflow (5 parallel web-research agents → an architect → 2 adversarial critics → a hardening pass) whose raw outputs are preserved under [`docs/research/`](../research/): `research-findings.json` (feature-parity, engine-robustness, macOS-APIs, coverage-tooling, just/CI), `adversarial-critiques.json` (the empirically-reproduced issues that reshaped the timing and coverage design), and `hardened-design.md` (the final source-of-truth design this RFC expands).
