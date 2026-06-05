# ADR 0017 — Global toggle hotkey via Carbon, with a pure Hotkey value

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0006](0006-hundred-percent-coverage-gate.md)

## Context

A global keyboard shortcut to toggle awake is the highest-value v2 item. It was
deferred from v1 precisely because a system-wide hotkey needs Carbon's
`RegisterEventHotKey` + an event-handler loop, which cannot run headless under
`xcrun xctest` and would otherwise drag untestable code into the coverage story.

## Decision

Split the feature across the coverage boundary:

- **Pure `Hotkey` (in coverage):** `keyCode` + a printable `keyLabel` + our own
  `Modifiers` OptionSet (command/option/control/shift) + a `displayString`
  computed property (e.g. `⌃⌥D`). The default is **⌃⌥D**. Fully tested
  (`HotkeyTests`), including every modifier branch of `displayString`.
- **`HotkeyManager` shim (excluded):** maps `Hotkey.Modifiers` to Carbon's mask,
  calls `RegisterEventHotKey`, installs one `kEventHotKeyPressed` handler, and fires
  an `onPressed` callback wired to `AppViewModel.toggle()`. `build.sh` links the
  `Carbon` framework; the shim is never compiled into the test dylib, so Carbon is
  absent from the coverage build.

The hotkey is on by default and can be disabled in Settings (`globalHotkeyEnabled`);
toggling the setting re-registers or unregisters via `updateHotkeyRegistration()`.

## Alternatives considered

- **`NSEvent.addGlobalMonitorForEvents`.** Rejected: requires Accessibility
  permission and is a coarser, less reliable hotkey mechanism than a registered hot
  key.
- **A user-rebindable hotkey with a recorder UI.** Deferred: v0.2 ships a fixed
  default ⌃⌥D; the pure `Hotkey` type already models arbitrary key/modifier combos,
  so a recorder is purely additive later.

## Consequences

### Positive
- The display logic and key model are pure and 100%-covered; only the ~40-line
  Carbon registration is excluded.
- One registered hot key, cleanly unregistered on toggle/quit.

### Negative / trade-offs
- The shortcut is fixed (⌃⌥D) in v0.2 — a rare conflict can't yet be rebound.
- Carbon is a legacy API, but it is the supported, Accessibility-free path for a
  registered global hot key on macOS.

### Follow-ups
- v2+: a hotkey-recorder Settings control writing a persisted `Hotkey`.
