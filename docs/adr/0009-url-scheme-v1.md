# ADR 0009 — `nodoze://` URL scheme ships in v1

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0012](0012-transition-planner-effect-plan.md), [ADR 0001](0001-caffeinate-subprocess-with-w-selfheal.md)

## Context

NoDoze is a menu-bar app, but a "keep awake" action is the kind of thing users want to script: from a Shortcut before a long render, from a `launchd` job, from a build script, or from a Stream Deck. macOS gives a single-binary app a free automation surface — a custom URL scheme registered via `CFBundleURLTypes` and delivered through `application(_:open:options:)`. Shipping it in v1 is cheap because the only genuinely new code is parsing and dispatch, both of which are pure.

The constraint NoDoze imposes on itself is the coverage boundary ([RFC 0001 §4.3](../rfcs/0001-nodoze.md)): a file is in-coverage **iff** it makes zero impure calls and contains no view bodies, and the hard 100% region/line/function gate covers the logic layer. A URL handler is tempting to write as a single AppKit method that parses, branches, and calls the controller — which would bury real branching logic (scheme matching, route dispatch, minutes clamping) in an excluded shim. That is exactly the anti-pattern the planner architecture exists to prevent.

External input is also adversarial: `minutes=-5`, `minutes=0`, `minutes=abc`, and integer-overflow values must not spawn `caffeinate` with garbage, and a foreign scheme (`https://`, `caffeine://`) must be ignored, not crash.

## Decision

The `nodoze://` URL scheme **ships in v1**, split into two pure, in-coverage functions and one thin excluded hand-off.

`AwakeRoute.parse(_ url: URL) -> AwakeRoute?` is pure and in-coverage. It recognizes exactly these routes:

- `nodoze://start?minutes=N` → `.start(N)`
- `nodoze://start` (no `minutes`) → `.startIndefinite`
- `nodoze://stop` → `.stop`
- `nodoze://toggle` → `.toggle`
- `nodoze://extend?minutes=N` → `.extend(N)`

Parsing is **permissive**: `minutes` is captured as a raw `Int?` (a non-numeric or overflowing value yields `nil`, never a trap). A foreign scheme returns `nil`.

`AwakeRoute.effect(for:) -> RouteEffect` is also pure and in-coverage. It performs dispatch and **clamps minutes through the shared `Duration.clamp`** (`seconds <= 0 → nil`), so `start?minutes=-5`, `start?minutes=0`, and `extend?minutes=0` resolve to a no-op `RouteEffect` rather than a degenerate activation. Clamping lives here, at the same boundary as `SessionController.activate/extend`, so there is exactly one clamp rule in the codebase.

Only `application(_:open:options:)` in `NoDozeApp.swift` is excluded: it receives the `URL`, calls `AwakeRoute.parse` → `AwakeRoute.effect`, and forwards the resulting `RouteEffect` to the `@MainActor` `SessionController`. It contains zero branching logic.

Registration is via `CFBundleURLTypes` in `Info.plist` (one entry: `CFBundleURLName = com.alexnodeland.nodoze`, `CFBundleURLSchemes = ["nodoze"]`).

## Alternatives considered

- **One AppKit method that parses + branches + calls the controller.** Rejected: it buries scheme matching, dispatch, and clamping in an excluded file, defeating the 100% gate and violating the shim-audit rule.
- **Defer the scheme to v2.** Rejected: the incremental cost is two pure functions plus an `Info.plist` entry; deferring would forgo a genuine automation win for no saving.
- **Clamp inside `parse`.** Rejected: `parse` stays a permissive raw decoder; clamping belongs with effect resolution so the single `Duration.clamp` rule governs URL, popover, and menu paths identically.
- **A full CLI / AppleScript dictionary.** Rejected for v1: heavier surface, weaker testability; the URL scheme covers the scripting use cases now.

## Consequences

### Positive

- Scheme matching, route dispatch, and minutes clamping are all pure and inside the 100% gate; only the trivial AppKit hand-off is excluded.
- Adversarial input (`-5` / `0` / `abc` / overflow / foreign scheme) is handled by tested branches, not runtime surprises.
- One clamp rule (`Duration.clamp`) governs every activation path, so URL and UI behavior cannot diverge.

### Negative / trade-offs

- The `application(_:open:)` hand-off itself is untested by the gate (accepted: it is zero-logic, asserted by the shim-audit rule).
- Permissive parsing means a malformed `minutes` silently becomes a no-op rather than reporting an error to the caller — there is no URL-level error channel in v1.
- A custom scheme is unauthenticated; any local process can drive NoDoze. Acceptable for a sleep utility, but noted.

### Follow-ups

- `AwakeRouteTests.swift` covers every route, every reject/clamp branch (`-5`, `0`, `abc`, overflow), and foreign-scheme rejection (see [RFC 0001 AC-11](../rfcs/0001-nodoze.md)).
- Enables scripting from Shortcuts / `launchd` / build scripts without a separate CLI.
- A v2 richer automation surface (CLI, AppleScript, x-callback-url return values) can layer on top of `AwakeRoute` without changing the parse/effect split.
