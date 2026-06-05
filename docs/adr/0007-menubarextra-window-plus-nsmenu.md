# ADR 0007 — `MenuBarExtra(.window)` popover + right-click `NSMenu` via `statusItem` KVC

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0010](0010-target-macos-26-liquid-glass.md), [ADR 0002](0002-monotonic-authoritative-timing.md), [ADR 0008](0008-smappservice-login-item.md)

## Context

NoDoze is an `LSUIElement` menu-bar app whose central affordance is a **live countdown** while the Mac is kept awake. The popover must re-render every second (`mm:ss` / `h:mm:ss`) without the controller pushing a timer tick per frame, and it must carry the Liquid Glass look that [ADR 0010](0010-target-macos-26-liquid-glass.md) commits to (`.glassEffect`, macOS 26.0 minimum).

SwiftUI's `MenuBarExtra` ships two mutually-exclusive styles. `.menu` renders an `NSMenu`-backed dropdown: lightweight, but its rows are snapshotted when the menu opens and **cannot live-update** — a countdown frozen at its open-time value is unacceptable for the product's headline feature. `.window` renders an arbitrary SwiftUI view in a popover, where a `TimelineView(.periodic)` drives the countdown locally off the monotonic clock ([ADR 0002](0002-monotonic-authoritative-timing.md)) with no per-tick plumbing from `SessionController`.

Choosing `.window` for the live UI forfeits the free right-click `NSMenu` that `.menu` provides. We still want a conventional right-click menu (Settings / About / Quit). `MenuBarExtra` exposes no public hook to its underlying `NSStatusItem`, so a secondary mechanism is required to attach an `NSMenu`. The glyph is `cup.and.saucer` (idle) / `cup.and.saucer.fill` (active) regardless of style.

## Decision

NoDoze uses **`MenuBarExtra(_:systemImage:) { … }.menuBarExtraStyle(.window)`** for the primary affordance: left-click opens a Liquid Glass `PopoverView` whose countdown is a `TimelineView(.periodic)` reading `MonotonicClock`.

The right-click menu is attached in `NoDozeApp.swift` (the composition root, excluded from coverage) by reaching the backing status item through the **private KVC key**: `statusItem = MenuBarExtra-internal-value(forKey: "statusItem") as? NSStatusItem`. A **local `NSEvent` monitor** (`.rightMouseDown` / `.leftMouseDown` over the status button) pops the `NSMenu` (Settings, About, Quit) on right-click while letting SwiftUI own left-click. This is the battle-tested StatusBar pattern. Because the KVC key resolves lazily (the status item may be `nil` on first access at launch), access is wrapped in a **lazy-retry**: re-attempt on a short delay until the item materialises, then install the monitor and menu once.

This crosses no API contract that affects the logic core — `NoDozeApp.swift` is `@main` glue with zero decisions, audited out of the gate per the RFC boundary rule.

## Alternatives considered

- **`MenuBarExtra(.menu)` only.** Native right-click menu and no private API. Rejected: an `NSMenu`-backed dropdown snapshots its rows at open time and cannot live-update the countdown — it defeats the product's headline feature.
- **`.window` with a SwiftUI context menu / in-popover buttons instead of an `NSMenu`.** Avoids the KVC key. Rejected: a context menu requires opening the popover first (no true right-click affordance), and it diverges from the StatusBar reference and the expected macOS menu-bar idiom.
- **A hand-rolled `NSStatusItem` (drop `MenuBarExtra` entirely).** Full control over both clicks. Rejected: forfeits SwiftUI scene integration and the `.glassEffect` popover wiring, and reintroduces more AppKit lifecycle code than the KVC reach-through it replaces.
- **Per-tick countdown pushed from `SessionController`.** Would let `.menu` "update". Rejected: still cannot mutate an open `NSMenu` row, and it couples view refresh to controller ticks instead of the local `TimelineView`.

## Consequences

### Positive
- The popover live-updates the countdown via `TimelineView(.periodic)` with no controller-driven per-frame plumbing.
- Liquid Glass `.glassEffect` popover is available; matches [ADR 0010](0010-target-macos-26-liquid-glass.md) and the StatusBar reference.
- Conventional right-click menu (Settings / About / Quit) is preserved despite using `.window`.

### Negative / trade-offs
- Depends on a **private KVC key** (`"statusItem"`); a future SwiftUI release could rename or remove it. The lazy-retry guards only the launch-timing `nil`, not a key rename.
- The reach-through and event-monitor code lives in `NoDozeApp.swift` and is **excluded from the 100% gate** (entry/glue), so it carries no automated coverage.
- A local `NSEvent` monitor must be installed once and not leaked; right/left-click disambiguation is manual.

### Follow-ups
- If the KVC key breaks on a future macOS, the fallback is a hand-rolled `NSStatusItem` (the rejected alternative, promoted) — a contained, glue-only change.
- Enables the v2 user-editable preset list and additional menu items without touching the logic core.
- The popover's countdown formatting is exercised through the in-coverage `DurationFormatter` ([ADR 0012](0012-transition-planner-effect-plan.md) boundary), so the rendered string is tested even though the view body is not.
