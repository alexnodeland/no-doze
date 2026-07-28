# ADR 0013 — Spawn-before-kill handoff + start confirmation + debounce

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0001](0001-caffeinate-subprocess-with-w-selfheal.md), [ADR 0002](0002-monotonic-authoritative-timing.md), [ADR 0012](0012-transition-planner-effect-plan.md)

## Context

NoDoze wraps `/usr/bin/caffeinate` as a subprocess behind the `SleepPreventing` port. Several user actions — `extend(by:)`, re-activating with a new duration, switching between timed and indefinite, and `didWake()` reconciliation ([ADR 0002](0002-monotonic-authoritative-timing.md)) — require replacing the running `caffeinate` child with a freshly-spawned one carrying a corrected `-t`. A naive replacement (`SIGTERM` the old child, then spawn the new) opens a **zero-assertion window**: between the old process releasing its IOKit assertion and the new one establishing its own, the Mac is unprotected and may begin to sleep. It also produces a `terminationHandler` storm on every extend.

Two empirically-verified facts from the design make this sharp. First, `caffeinate -w <pid>` exits in roughly 9 ms if `<pid>` is already dead at launch — a spawn can therefore "succeed" yet hold no assertion, leaving the menu bar showing "awake" over a sleeping Mac (G4). Second, rapid taps on extend or a preset (or a burst of `nodoze://` URL events) can fire several activations within a few hundred milliseconds, each tearing down and rebuilding the child.

These are ordering, confirmation, and de-duplication concerns — exactly the risky logic [ADR 0012](0012-transition-planner-effect-plan.md) lifts into the pure, 100%-covered `TransitionPlanner`.

## Decision

On any replacement transition the `TransitionPlanner` emits a **spawn-before-kill handoff**: `spawnNew(newArgv, e+1)`, then `confirmStart`, then `stopOld(e)`. The new child is spawned and **confirmed alive before** the old child is `SIGTERM`'d, so at least one assertion is held at every instant.

The `SleepPreventing.start(arguments:)` shim returns `Bool`: `true` only if the child is still running after a short grace beat, `false` if it exited within it (the ~9 ms immediate-exit case). A `false` result raises `engineFailedToStart(e)`; the `SessionController` then stays `idle` (or tears down a failed handoff target), surfaces an error, and **never commits to an `awake*` state without a confirmed live assertion** (G4). The old child is only stopped after the new one is confirmed, so a failed spawn during a handoff leaves the original assertion intact.

Rapid activations and extends are **coalesced within a 250 ms debounce window** so a burst yields a single handoff. Re-tapping the current mode is a no-op (e.g. `activate(.indefinite)` while already `awakeIndefinite`).

Every replacement bumps the session **`epoch`** (`UInt64`). Each spawn, scheduler, and notification carries its epoch; callbacks whose epoch no longer matches the current session are ignored. This **epoch de-duplication** guarantees **at most one owned child**: after `stopOld(e)`, the old child's `terminationHandler` is already nil'd and its stale epoch is rejected, so the handoff never leaves two live, owned `caffeinate` processes.

## Alternatives considered

- **Kill-then-spawn (stop old, then start new).** Simplest, but opens the zero-assertion window the Mac can sleep through, and replays a `terminationHandler` on every extend. Rejected.
- **Mutate the running child's timeout in place.** `caffeinate` has no API to change `-t` after launch; the only mechanism is a new process. Not possible.
- **No debounce, handle each event eagerly.** A burst of taps spawns and kills several children in quick succession — wasteful, and widens the window for epoch/handoff races. Rejected for 250 ms coalescing.
- **Trust the spawn unconditionally (no `Bool` confirmation).** Cheaper, but reintroduces the silent "awake icon over a sleeping Mac" failure when `-w <pid>` immediate-exits. Rejected; start confirmation is load-bearing for G4.

## Consequences

### Positive
- No zero-assertion gap on extend, re-activate, mode-switch, or wake reconciliation.
- The UI can never show "awake" without a genuinely held assertion.
- At most one owned `caffeinate` child at any time, enforced by epoch de-duplication.
- Handoff ordering, confirmation, debounce, and dedup are pure planner output, fully exercised by `TransitionPlannerTests` and `SessionControllerTests`.

### Negative / trade-offs
- A brief overlap where **two** assertions are held during a handoff (harmless — both keep the Mac awake; the older is released within ~1–2 s).
- The grace-beat confirmation adds a small, deterministic latency to every start and handoff.
- The 250 ms debounce slightly delays the effect of a deliberate rapid double-tap (an accepted, near-imperceptible cost).

### Follow-ups
- `FakeEngine` must simulate both immediate-exit (`start -> false`) and external termination so AC-3 and AC-5 are covered.
- Tunes the `didWake()` reconciliation path in [ADR 0002](0002-monotonic-authoritative-timing.md), which reuses the same handoff sequence.
- The 250 ms debounce window is a candidate for a Settings-exposed advanced value in v2.

## Amendment (2026-07-28)

Two additions use this handoff rather than inventing another:

- **`.flagsChanged`** — `caffeinate` fixes its assertions at spawn, so adopting a
  mid-session settings change means re-spawning. Same spawn-before-kill sequence, with
  the deadline carried over untouched so the countdown does not move.
- **The extend debounce** (250 ms, RFC 0001 §6.1 F6) is now implemented, in
  `SessionCoordinator`. It was specified from the start and never built, so rapid taps
  performed one full handoff each. Coalescing them means one handoff per burst.

Session ids are also monotonic across idle gaps now (`PlanContext.lastEpoch`), so the
epoch key this ADR relies on to route per-session callbacks cannot be reused by a
later session.
