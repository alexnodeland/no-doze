# Architecture Decision Records

These ADRs are the ground-truth record of NoDoze's architectural decisions. They
are extracted from [RFC 0001](../rfcs/0001-nodoze.md) and the hardened design under
[`../research/`](../research/). Each is immutable once Accepted; a reversal is a new
ADR that supersedes the old one.

Format: a lightweight [MADR](https://adr.github.io/madr/)-style template
([`0000-template.md`](0000-template.md)) — Context, Decision, Alternatives considered,
Consequences.

| ADR | Title | Status |
|---|---|---|
| [0001](0001-caffeinate-subprocess-with-w-selfheal.md) | Engine is a `caffeinate` subprocess with `-w <ownPID>` self-heal | Accepted |
| [0002](0002-monotonic-authoritative-timing.md) | Monotonic-authoritative timing with sleep/wake reconciliation | Accepted |
| [0003](0003-assertion-flag-defaults.md) | Assertion flags default `-d -i`; "allow display sleep" → `-i`; lid-closed (AC-only) → `+-s` | Accepted |
| [0004](0004-pure-swiftc-build.md) | Pure `swiftc` build — no SPM, no Xcode project | Accepted |
| [0005](0005-justfile-primary-runner.md) | `justfile` is the primary command runner (thin `Makefile` mirror) | Accepted |
| [0006](0006-hundred-percent-coverage-gate.md) | Hard 100% coverage gate on the logic layer via `llvm-cov` | Accepted |
| [0007](0007-menubarextra-window-plus-nsmenu.md) | `MenuBarExtra(.window)` popover + right-click `NSMenu` | Accepted |
| [0008](0008-smappservice-login-item.md) | Launch-at-login via `SMAppService`; status mapping is pure | Accepted |
| [0009](0009-url-scheme-v1.md) | `nodoze://` URL scheme ships in v1 | Accepted |
| [0010](0010-target-macos-26-liquid-glass.md) | Target macOS 26 with Liquid Glass SwiftUI | Accepted |
| [0011](0011-distribution-homebrew-cask.md) | Distribution via Homebrew cask in `alexnodeland/homebrew-tap` | Accepted |
| [0012](0012-transition-planner-effect-plan.md) | Pure `TransitionPlanner` emits an `Effect` plan; shims are interpreters | Accepted |
| [0013](0013-spawn-before-kill-handoff.md) | Spawn-before-kill handoff + start confirmation + debounce | Accepted |
| [0014](0014-battery-auto-off-hysteresis.md) | Battery auto-off uses hysteresis | Accepted |
| [0015](0015-honest-caffeinated-parity-framing.md) | Honest Caffeinated-parity scope & framing | Accepted |
| [0016](0016-trigger-coordinator-model.md) | Automatic triggers via a pure TriggerCoordinator (v0.2) | Accepted |
| [0017](0017-global-hotkey.md) | Global toggle hotkey via Carbon, with a pure Hotkey value (v0.2) | Accepted |
| [0018](0018-in-app-updates.md) | In-app updates: detect, notify, assisted self-install (v0.3) | Accepted |
