# ADR 0002 — Monotonic-authoritative timing with sleep/wake reconciliation

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0001](0001-caffeinate-subprocess-with-w-selfheal.md), [ADR 0012](0012-transition-planner-effect-plan.md), [ADR 0013](0013-spawn-before-kill-handoff.md)

## Context

NoDoze must show a correct "time remaining" countdown for an `awakeUntil` session and end that session at the right wall-clock moment. Two facts make naive timing wrong:

1. **`caffeinate -t` drifts across real sleep.** Under the default `-d -i` (idle-class) assertions, a Mac can still sleep — lid-close on battery or forced sleep. When it sleeps, the `caffeinate` child process is frozen and its kernel timeout countdown pauses with it, while real time keeps advancing. This was verified empirically on macOS 26.5 (Darwin 25.5.0): a `-t` deadline measured from a frozen process lags real elapsed time by the full sleep duration. So `-t` cannot be the authoritative source of "time remaining."
2. **A wall-clock `Date` deadline is corruptible.** Storing an absolute `Date` deadline and comparing against `Date()` breaks on NTP correction, DST transitions, and manual clock changes — any of which can move the wall clock forward or backward and either expire early or never expire.

We need a time base that advances during sleep (so the countdown reflects real elapsed time) and is immune to clock adjustments, while still being able to display an absolute "until 3:45 PM" in the popover.

## Decision

Remaining-duration math is **monotonic-authoritative**. The `MonotonicClock` port exposes `nowMono() -> MonoInstant`, backed by `mach_continuous_time`, which **advances during system sleep** and is **immune to NTP / DST / manual clock changes**. The single source of truth for time left is:

```
remaining = max(0, deadlineMono − clock.nowMono())
```

`caffeinate`'s `-t` is only a **same-session hint**: at spawn we pass the integer `remaining`, so the kernel timer and our monotonic timer agree *while the Mac is awake*. `-t` is never read back and never authoritative.

`awakeUntil` also stores a `displayDeadline: Date` (from the same clock's `wallNow()`), used **only** to render an absolute "until HH:MM" in the popover. It is never used for any expiry decision.

On `.didWake` (emitted by the `SystemPowerObserving` port), the `TransitionPlanner` **reconciles**: it recomputes `rem = max(0, deadlineMono − nowMono())`. If `rem == 0` the session ended during sleep — it emits `nilHandler(e), stop(e), fireEnded(e)` and returns to `idle`. Otherwise it **respawns** `caffeinate` with the corrected `-t rem` under a bumped epoch via the spawn-before-kill handoff (`spawnNew(-t rem, e+1), confirmStart, stopOld(e), reArmScheduler(rem, e+1)`). `awakeIndefinite` needs no reconciliation, so `.didWake` is a no-op there; `.willSleep()` is a no-op in every state because the monotonic base survives sleep on its own.

## Alternatives considered

- **`caffeinate -t` as the authoritative deadline.** Rejected: the frozen child's timer pauses during sleep, so the displayed countdown drifts by the full sleep duration and the session ends late.
- **Wall-clock `Date` deadline compared against `Date()`.** Rejected: corrupted by NTP, DST, and manual clock changes; can expire early or never.
- **Interval-only countdown (no stored `Date` at all).** Rejected: loses the "expires at HH:MM" absolute display and a stable anchor for the restore-last-session feature.

## Consequences

### Positive
- Countdown stays correct across real system sleep and across any wall-clock jump.
- The session ends at the right real-time moment; `didWake` reconciliation closes the sleep-drift gap exactly.
- Display ("until 3:45 PM") and timing logic are cleanly separated — display can be wrong without affecting correctness.

### Negative / trade-offs
- Every wake of an `awakeUntil` session forces a `caffeinate` respawn (extra process churn and an epoch bump), even when only a little time has passed.
- Two clocks (`nowMono()` and `wallNow()`) add surface area; misusing `wallNow()` for an expiry decision would reintroduce the corruption bug. The boundary rule (no `Date()` in logic files) and code review guard against this.

### Follow-ups
- `FakeClock` exposes independently-settable monotonic and wall values so reconciliation can be tested without real sleep: advance mono by a sleep delta, fire `didWake()`, assert respawn-with-corrected-`-t` and the expired-during-sleep path (RFC AC-7).
- `TransitionPlanner` owns the reconciliation branch, keeping it in the 100% coverage gate ([ADR 0012](0012-transition-planner-effect-plan.md)); the respawn reuses the handoff from [ADR 0013](0013-spawn-before-kill-handoff.md).
