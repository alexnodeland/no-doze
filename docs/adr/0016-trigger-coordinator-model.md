# ADR 0016 — Automatic triggers via a pure TriggerCoordinator

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0012](0012-transition-planner-effect-plan.md)

## Context

v2 calls for "triggers" — keep the Mac awake automatically while a chosen app is
running or an external display is connected (Amphetamine's signature feature).
The hard part is not detecting the condition; it is resolving the conflict between
an *automatic* trigger and *manual* control: if a trigger activates a session and
the user then clicks Stop while the app is still running, naively re-evaluating the
trigger would immediately re-activate — "Stop" would not stop. The existing
SessionController state machine is rigorously tested at 100% coverage and should
not be rewritten to absorb this.

## Decision

Triggers drive the **existing** SessionController via ordinary `activate`/`deactivate`
events; the *when* is decided by two pure, in-coverage types:

- **`TriggerPolicy.shouldHoldAwake(TriggerConditions) -> Bool`** — pure demand: any
  watched app running, or (external-display trigger enabled AND a display connected).
- **`TriggerCoordinator`** — a small pure state machine resolving manual-vs-trigger:
  - A trigger only starts a session when nothing is active (`demandChanged`).
  - A trigger only stops the session it started (`triggerHeld`), never a manual one.
  - If the user manually stops while a trigger still demands awake, re-activation is
    `suppressed` until the demand clears — so "Stop" actually stops. This is the same
    hysteresis idea as the battery policy ([ADR 0014](0014-battery-auto-off-hysteresis.md)).

The impure side is two zero-logic shims: `AppMonitor` (NSWorkspace launch/quit →
running bundle-id set) and `DisplayMonitor` (CGDisplay reconfiguration → external-
display Bool). `AppViewModel` recomputes `TriggerConditions` on each change, asks the
coordinator for an action, and forwards it to the controller.

## Alternatives considered

- **Add a `triggerHeld` flag to `AwakeState`.** Rejected: it bloats the 100%-covered
  core and entangles every transition with trigger semantics.
- **Let triggers call activate/deactivate directly from the shims.** Rejected: the
  manual/trigger conflict logic would live in untestable view/shim code.
- **No suppression (re-evaluate freely).** Rejected: makes manual "Stop" useless while
  a trigger condition holds.

## Consequences

### Positive
- The risky interaction logic is pure and 100%-covered (`TriggerPolicyTests`,
  `TriggerCoordinatorTests`), including the suppression lifecycle.
- The core state machine is untouched; triggers compose via existing events.

### Negative / trade-offs
- `AppViewModel` owns the wiring (running-set, demand, manual notifications) and is
  excluded from coverage — kept thin and mechanical.
- Suppression clears only when demand goes false; a user who stops but keeps the app
  open stays stopped until the app quits (documented, intended).

### Follow-ups
- v2+: Wi-Fi SSID and CPU-load triggers slot into `TriggerConditions` with new shims.
- A richer Settings UI for picking apps (currently bundle IDs, comma-separated).
