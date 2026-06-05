# ADR 0008 — Launch-at-login via `SMAppService`; status mapping is pure

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md); [ADR 0012](0012-transition-planner-effect-plan.md) (shims are zero-branch interpreters); [ADR 0006](0006-hundred-percent-coverage-gate.md) (logic-layer 100% gate)

## Context

NoDoze must offer a "Launch at login" toggle. The modern, non-deprecated API for a menu-bar app to register itself as a login item is `SMAppService.mainApp` (`register()` / `unregister()`, both `throws`), with the current state read from `SMAppService.mainApp.status`.

Three forces constrain the design:

1. **NoDoze is not sandboxed** (`com.apple.security.app-sandbox = false`, see [RFC 0001 §10](../rfcs/0001-nodoze.md)). `SMAppService.mainApp` is the correct surface for an unsandboxed app bundle; it does not require a separate helper bundle or a `LoginItems` directory.
2. **`SMAppService` mutates real login state** and reads it from the live system. It is therefore an io-shim, excluded from the coverage gate — it cannot run under `xcrun xctest` without changing the user's actual login items.
3. **The shim-audit rule** ([RFC 0001 §4.3](../rfcs/0001-nodoze.md), [ADR 0012](0012-transition-planner-effect-plan.md)) forbids any io-shim from containing a branch with logic. The raw `.status` is a multi-arm enum (`enabled`, `notRegistered`, `requiresApproval`, `notFound`), and turning it into UI state is exactly the kind of branching that must not live in an untested file. `.requiresApproval` (the user must approve in System Settings) and `.notFound` (the bundle is not where launch services can find it — typically still in `~/Downloads` rather than `/Applications`) each demand distinct user-facing guidance, so the mapping is real, branching logic.

## Decision

NoDoze registers launch-at-login through `LoginItemControlling`, the port whose real shim (`LoginItem.swift`) wraps `SMAppService.mainApp`:

- `register() throws` and `unregister() throws` forward directly to `SMAppService.mainApp.register()` / `.unregister()`. A thrown error propagates to the caller (`SettingsView`), which **reverts the toggle** — the toggle reflects only confirmed state.
- The shim exposes `status: LoginItemRawStatus` and contains **zero branches**. It reads `SMAppService.mainApp.status`, maps it to the raw enum 1:1, and hands it to the pure function below.

All interpretation lives in the in-coverage logic file `LoginItemStatus.swift`:

```
LoginItemStatus.resolve(_ raw: LoginItemRawStatus) -> (isEnabled: Bool, needsApproval: Bool, notFound: Bool)
```

The four arms map as:

- `.enabled` → `(isEnabled: true,  needsApproval: false, notFound: false)`
- `.notRegistered` → `(isEnabled: false, needsApproval: false, notFound: false)`
- `.requiresApproval` → `(isEnabled: false, needsApproval: true,  notFound: false)` → surface a **"Approve in System Settings"** hint
- `.notFound` → `(isEnabled: false, needsApproval: false, notFound: true)` → surface **"move NoDoze to /Applications"** guidance

`SettingsView` renders the toggle from `isEnabled`, the System Settings hint from `needsApproval`, and the relocation guidance from `notFound`. None of these decisions touch the shim.

## Alternatives considered

- **`SMLoginItemSetEnabled` + a separate login-item helper bundle.** Deprecated since macOS 13; requires shipping and codesigning a helper, contradicting the pure-`swiftc`, single-bundle build ([ADR 0004](0004-pure-swiftc-build.md)). Rejected.
- **`LSSharedFileList` / writing to `~/Library/...LoginItems`.** Long-deprecated, fragile, and surfaces no approval/relocation status. Rejected.
- **Mapping `.status` inside the shim with a `switch`.** Violates the shim-audit rule and would push genuine branching logic outside the 100% gate, exactly the failure mode [ADR 0012](0012-transition-planner-effect-plan.md) exists to prevent. Rejected in favour of `LoginItemStatus.resolve`.
- **Sandboxing the app.** Adds entitlement complexity and an App Store path that NoDoze explicitly does not pursue (NG4, [RFC 0001 §2.2](../rfcs/0001-nodoze.md)). Rejected.

## Consequences

### Positive

- All status-mapping branches are pure, synchronous, and covered to 100% by `LoginItemStatusTests.swift`; every arm (including the `requiresApproval` and `notFound` guidance paths) is asserted (AC-9).
- The user is never shown a stale or wrong toggle: `register()`/`unregister()` errors revert it, and `.requiresApproval` / `.notFound` produce actionable guidance instead of a silent failure.
- The shim stays trivial and audit-clean, keeping `SMAppService` — which mutates real login state — out of the coverage denominator without leaving its logic untested.

### Negative / trade-offs

- The actual `SMAppService` calls and their thrown errors are exercised only manually, not in CI; the gate proves the mapping is correct, not that the OS registration succeeds.
- `.requiresApproval` cannot be resolved programmatically — the user must approve in System Settings; NoDoze can only guide, not complete, that step.
- Relying on the unsandboxed `SMAppService.mainApp` path forecloses a future Mac App Store build without rework.

### Follow-ups

- `SettingsTests.swift` covers the toggle behaviour through `FakeLoginItem`, including the **enable-that-throws-reverts** path and the disable/unregister path.
- A deep link or button to open the relevant System Settings pane for the `requiresApproval` case is a candidate v1.x enhancement.
