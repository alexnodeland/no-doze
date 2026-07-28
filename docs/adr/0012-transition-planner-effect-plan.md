# ADR 0012 — Pure `TransitionPlanner` emits an `Effect` plan; shims are interpreters

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md); [ADR 0006](0006-hundred-percent-coverage-gate.md); [ADR 0013](0013-spawn-before-kill-handoff.md); [ADR 0002](0002-monotonic-authoritative-timing.md)

## Context

NoDoze claims a hard 100% region/line/function coverage gate on its logic layer. Adversarial review found that claim hollow: the genuinely risky behaviour — the order in which `caffeinate` is spawned and SIGTERM'd, the spawn-before-kill handoff, de-duplication of overlapping callbacks (timer expiry plus engine termination for one session), start-failure handling, and sleep/wake reconciliation — lived inside the `CaffeinateEngine` shim, which is *excluded* from the gate because it spawns a real process. Coverage measured the easy arithmetic and skipped the part most likely to leak a power assertion or show "awake" over a sleeping Mac.

The constraint is firm: a file is in-coverage **iff** it makes zero direct impure calls (`Process`, `Timer`, `Date()`, `SMAppService`, `UN*`, IOKit, `NSWorkspace`) and contains zero view bodies. The shim-audit rule goes further: an io-shim may contain no branch with logic. Risky logic must therefore be lifted out of the shims into pure, in-coverage code, or it cannot be tested at all under `xcrun xctest`.

## Decision

A pure function is the single source of all session decisions:

```
TransitionPlanner.plan(state: AwakeState, event: Event, now: MonoInstant) -> [Effect]
```

It maps a `(state, event, now)` triple to an **ordered list of `Effect`s** (`spawn`, `spawnNew`, `confirmStart`, `stopOld`, `nilHandler`, `armScheduler`, `cancelScheduler`, `scheduleNotification`, `cancelNotification`, `fireEnded`, `surfaceError`, `publishRemaining`, …). `Effect` is a value enum in `AwakeState.swift`. The planner is synchronous, deterministic, and takes the monotonic instant as a parameter rather than reading a clock — so every ordering and edge case is reproducible from literals.

`SessionController` is a thin applier: it holds the `epoch`, clamps durations at its boundary, calls `plan(...)`, and dispatches each returned `Effect` to the corresponding port. It owns no decision of its own beyond wiring confirmed-start back into the state. The io-shims become **literal interpreters with zero branches** — `CaffeinateEngine.start` runs a `Process` and returns a `Bool`; `stop` nils the handler then SIGTERMs; nothing decides anything.

This puts spawn ordering, the handoff, dedup, start-failure, and reconciliation **inside** the gate: e.g. `plan(awakeUntil(d,e), extend(300), now)` must equal the exact ordered list `[spawnNew(-t 800, e+1), confirmStart, stopOld(e), reArmScheduler(800,e+1), cancelNotification(e), scheduleNotification(800,e+1)]`, and `plan(awakeUntil, didWake)` with zero monotonic-remaining must equal `[nilHandler(e), stop(e), fireEnded(e)]`. A stale-epoch callback yields `[]`.

## Alternatives considered

- **Imperative SessionController calling ports directly.** Rejected: the ordering logic then lives in code that must call real ports, so it is either untestable or only testable through elaborate mock-call-order assertions — exactly the hollow-coverage trap.
- **Excluding the engine and accepting <100% there.** Rejected: it concedes the central correctness surface to "untested by design" and makes the headline coverage claim dishonest.
- **A reducer returning the next state only (no effects).** Rejected: the dangerous part is the *side-effect ordering* (spawn-before-kill, handler-nil-before-stop), which a state-only reducer cannot express or test.

## Consequences

### Positive
- The honest answer to "is the 100% claim real?": every spawn-ordering, handoff, dedup, start-failure, and reconciliation decision is a pure assertion over `[Effect]`, in-coverage.
- Shims shrink to zero-branch interpreters, enforceable by the shim-audit rule and `CoverageManifestTests`.
- The handoff ([ADR 0013](0013-spawn-before-kill-handoff.md)) and `didWake` reconciliation ([ADR 0002](0002-monotonic-authoritative-timing.md)) are specified as exact effect lists, not prose.

### Negative / trade-offs
- An effect-plan indirection is more machinery than direct calls; readers must follow `event → [Effect] → port`.
- The `Effect` enum and the applier must stay in lockstep — a new effect needs a planner case, an applier arm, and a test.
- The gate proves the *plan* is correct, not that a shim faithfully interprets it; fidelity rests on the zero-branch rule, not on coverage.

### Follow-ups
- `TransitionPlannerTests.swift` enumerates every transition-table row as an exact ordered-`[Effect]` assertion, including no-ops (`[]`) for clamps, debounced re-taps, and stale epochs.
- `CoverageManifestTests` pins the in-coverage file set so the denominator cannot drift.
- v2 triggers and global hotkey enter as new `Event` cases routed through the same planner, inheriting the gate for free.

## Amendment (2026-07-28)

"Enforceable by the shim-audit rule" was aspirational: the rule was prose and nothing
checked it. `scripts/shim-audit.py` now budgets branch points per shim and runs in
`just check`. The same amendment moved the intent layer — when to touch the
controller, and how manual control and automatic triggers resolve — out of the view
model and into the covered `SessionCoordinator`, so the planner is no longer the only
part of the session path that is verified.
