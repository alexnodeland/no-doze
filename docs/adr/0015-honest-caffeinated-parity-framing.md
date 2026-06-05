# ADR 0015 — Honest Caffeinated-parity scope & framing

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0003](0003-assertion-flag-defaults.md), [ADR 0011](0011-distribution-homebrew-cask.md)

## Context

NoDoze enters a crowded "anti-sleep" category whose anchor reference is the paid app **Caffeinated**, alongside Amphetamine, KeepingYouAwake, Caffeine, and Theine. The temptation is to position NoDoze as a drop-in "fully-featured Caffeinated alternative." Two empirically-verified facts make that framing dishonest:

- **Clamshell-on-battery is impossible with `caffeinate`.** Under the default idle-class assertions (`-d -i`), a Mac still sleeps on lid-close on battery. The only flag that defers lid-close sleep is `-s` (`PreventSystemSleep`), and `-s` is **valid only on AC power** — it is inert on battery (verified on macOS 26.5). No combination of `caffeinate` flags keeps a lid-closed Mac awake on battery. A wrapper that implies otherwise invites "it sleeps when I close the lid" bug reports it cannot fix.
- **The two signature parity features are genuinely untestable headless.** A **global hotkey** requires Accessibility permission plus a Carbon/`CGEvent` event-tap loop that has no headless event loop under `xcrun xctest` — it cannot be exercised in the 100% logic-coverage gate. **Triggers** (activate while an app runs / on a Wi-Fi SSID / on CPU load / when an external display is connected) are Amphetamine's signature feature and a substantial, environment-coupled surface.

Goal **G7** of [RFC 0001](../rfcs/0001-nodoze.md) is to be honest about limitations and never claim parity NoDoze cannot deliver. This ADR fixes the v1 scope and the user-facing framing accordingly.

## Decision

NoDoze v1 is framed as **"NoDoze — a free menu-bar caffeinate"** (idle-sleep), **not** "a fully-featured Caffeinated alternative." This framing holds until a global hotkey and triggers land.

- The README headline reads **"NoDoze — a free menu-bar caffeinate."** Its **first paragraph** states the clamshell limitation plainly: with the lid closed on battery, no `caffeinate` flag can keep the Mac awake; the AC-only `-s` toggle ("Keep awake with lid closed", labelled "AC power only") is the honest best-effort. The same limitation appears on the GitHub Pages docs site landing page.
- **Global hotkey** is an explicit **v2 non-goal** (NG1), with the honest reason recorded: it needs Accessibility plus a Carbon/`CGEvent` loop that is untestable in a headless `xctest` run and therefore cannot satisfy the 100% gate.
- **Triggers** (app-running / Wi-Fi SSID / CPU / external-display) are an explicit **v2 non-goal** (NG2).
- The AC-only clamshell toggle is the **only** parity gesture toward lid-closed operation in v1; it is delivered honestly via the labelled `-s` flag per [ADR 0003](0003-assertion-flag-defaults.md), never enabled by default, and inert (not silently broken) on battery.

## Alternatives considered

- **Market as a "fully-featured Caffeinated alternative."** Rejected: clamshell-on-battery is impossible, so the claim is false and would generate unfixable bug reports and a credibility hit.
- **Fake clamshell-on-battery (e.g. spoof activity, disable lid-sleep via private/SMC paths).** Rejected: out of scope for a `caffeinate` wrapper, unsupported, and fragile across macOS releases.
- **Ship the global hotkey in v1 but exclude it from coverage.** Rejected: it would carve an untestable, permission-gated hole into the logic layer and undercut the 100% gate ([ADR 0006](0006-hundred-percent-coverage-gate.md)).
- **Stay silent on the limitation and let users discover it.** Rejected: violates G7; surprise failures erode trust faster than an honest README line.

## Consequences

### Positive

- Sets accurate expectations; pre-empts the most common predictable bug report category.
- Protects the credibility that the 100% logic-coverage gate and signed/notarized releases are meant to convey.
- Keeps the v1 surface small enough to test exhaustively; defers exactly the two features that resist headless testing.

### Negative / trade-offs

- NoDoze looks less feature-complete than Amphetamine/Caffeinated at first glance (no hotkey, no triggers).
- The clamshell caveat in the first paragraph may read as a weakness rather than honesty to some readers.

### Follow-ups

- v2: global hotkey (Accessibility + Carbon/`CGEvent`), triggers, fast-user-switch/screen-lock deactivation, `-u`/`-m` Advanced flags, in-app Sparkle updates, user-editable presets (RFC 0001 §6.3).
- Docs CI (`pages.yml`) must keep the clamshell note on the landing page; the README first-paragraph claim is a release-checklist item.
- No new tests are implied in the logic layer (this is a scope/framing decision); the AC-only `-s` toggle is already covered by the `CaffeinateArguments` clamshell-flag scenarios.
