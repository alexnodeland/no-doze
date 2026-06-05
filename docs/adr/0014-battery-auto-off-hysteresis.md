# ADR 0014 — Battery auto-off uses hysteresis

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0012](0012-transition-planner-effect-plan.md), [ADR 0002](0002-monotonic-authoritative-timing.md)

## Context

NoDoze keeps a Mac awake by holding `caffeinate` idle-class assertions (`-d -i`). Under those default flags the Mac can still sleep on critically low battery, but until that point NoDoze actively works against the laptop's own power management. A "keep awake" tool that drains a battery to empty unattended is a real failure mode, so NoDoze turns itself off when the charge falls to a low threshold while running on battery.

The hard constraint is **threshold flapping**. The battery percentage reported by IOKit is not monotonic — it jitters by a point or two as load changes and as the gauge re-estimates. A naive rule (`auto-off when percent <= low`) re-evaluated on every `SystemPowerObserving.lowPower(BatterySnapshot)` callback would oscillate at the boundary: 19% triggers off, the gauge bounces to 20% and re-arms, drops to 19% and triggers off again, and so on. Each cycle would spawn/terminate `caffeinate` and fire a user notification — a storm at the exact moment the user least wants noise.

Three further snapshot shapes must be handled deterministically: **charging** (the user plugged in — draining concern is gone), **no battery** (a desktop Mac), and **unknown** (IOKit could not read a source). None of these should auto-off.

Because this decision sits on a hot, event-driven path and must be 100% covered (see [ADR 0006](0006-hundred-percent-coverage-gate.md)), it has to live in pure, synchronous logic — not buried in the IOKit shim, which is bound by the shim-audit rule to carry zero branches.

## Decision

NoDoze decides battery auto-off in a pure, in-coverage `BatteryPolicy` with **hysteresis** — separate trip and re-arm thresholds.

- `shouldAutoOff(snapshot)` returns `true` **iff** the snapshot is `onBattery`, not charging, has a known percentage, and `percent <= low`. The boundary is inclusive (`<=`), so `low = 20` trips at exactly 20%.
- After an auto-off trip, the policy is **disarmed** and re-arms only once `percent` rises **above** `low + margin` (default `low = 20`, `margin = 5`, re-arm at `> 25`). This yields the canonical 19/20/19 anti-flap behaviour: a bounce from 19% to 21% does **not** re-enable auto-off, so a subsequent 19% snapshot cannot re-trigger.
- `charging`, `noBattery`, and `unknown` snapshots always return `false`.

The decision is driven entirely by `SystemPowerObserving.lowPower(BatterySnapshot)`. In the state machine, an active session receiving `lowPower(snap)` where `BatteryPolicy.shouldAutoOff(snap)` is true transitions to `idle` with the planner-emitted effects `[nilHandler(e), cancelScheduler(e), stop(e), cancelNotification(e), notifyAutoOff]` (the indefinite case omits the scheduler/notification effects). The `notifyAutoOff` effect tells the user *why* the Mac was released. All ordering and the auto-off decision are produced by the pure `TransitionPlanner` and `BatteryPolicy`; the IOKit `PowerObserver` shim only maps `IOPSCopyPowerSourcesInfo` into a `BatterySnapshot` and emits the callback.

## Alternatives considered

- **Single-threshold rule (`percent <= low`, no hysteresis).** Simplest, but flaps at the boundary and produces a spawn/notify storm. Rejected — it is the exact bug this ADR exists to prevent.
- **Debounce by time instead of charge.** Suppress re-evaluation for N seconds after a trip. Rejected — time-based debouncing adds clock dependency and non-determinism to a 100%-covered pure function, and still re-arms at the same brittle threshold once the window elapses.
- **No auto-off; rely on macOS critical-battery sleep.** Rejected — the Mac would drain to its own critical floor while NoDoze keeps fighting idle sleep, defeating the safety goal and surprising the user.
- **Deciding in the IOKit shim.** Rejected — it violates the shim-audit rule (no branches in shims) and would put battery logic outside the coverage gate.

## Consequences

### Positive

- No flapping: at most one auto-off trip per battery descent through the threshold; no spawn/terminate/notify storm.
- Deterministic and fully synchronous, so every arm (trip, re-arm, charging, no-battery, unknown, boundary `==`) is unit-tested and 100%-covered.
- Honest user-facing behaviour: a single `notifyAutoOff` explains the release, and reconciliation/cleanup happen through the same planner effects as any other deactivation.

### Negative / trade-offs

- Two tunables (`low`, `margin`) instead of one; the re-arm gap means that after a low-battery trip, auto-off stays disarmed until the user charges meaningfully above `low + margin`, not merely back over `low`.
- Hysteresis is intentional state carried by the policy across `lowPower` events, so `BatteryPolicy` is not purely a function of the latest snapshot — its armed/disarmed flag must be threaded through and reset on a fresh activation.

### Follow-ups

- `BatteryPolicyTests.swift` covers: 19% not-charging trips; 20% boundary trips (inclusive); 15% charging does not; no-battery and unknown snapshots do not; and the hysteresis sequence (trip at 19%, 21% does not re-arm, re-arm only above 25%).
- Defers user-configurable `low`/`margin` to a v2 Advanced setting; v1 ships fixed defaults.
- Enables a future "low-battery warning without auto-off" mode by reusing the same armed/disarmed hysteresis machinery.
