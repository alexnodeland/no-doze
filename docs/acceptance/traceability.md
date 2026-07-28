# Acceptance traceability

Every Gherkin feature in this directory maps to one or more XCTest files in
[`Tests/`](../../Tests/). NoDoze is developed test-first: a scenario here becomes a
failing test, then the logic file is written to make it pass. The table below is the
contract between behaviour (features) and verification (tests) and the RFC acceptance
criteria ([RFC 0001 §7](../rfcs/0001-nodoze.md#7-acceptance-criteria)).

| Feature file | Primary test file(s) | RFC AC |
|---|---|---|
| [activation.feature](activation.feature) | `TransitionPlannerTests`, `SessionControllerTests`, `CaffeinateArgumentsTests` | AC-1, AC-2, AC-3 |
| [deactivation.feature](deactivation.feature) | `TransitionPlannerTests`, `SessionControllerTests` | AC-4 |
| [extend.feature](extend.feature) | `TransitionPlannerTests`, `SessionControllerTests` | AC-5 |
| [expiry-and-notification.feature](expiry-and-notification.feature) | `TransitionPlannerTests`, `SessionControllerTests` | AC-6 |
| [sleep-wake-survival.feature](sleep-wake-survival.feature) | `TransitionPlannerTests`, `SessionControllerTests` | AC-7 |
| [crash-safety.feature](crash-safety.feature) | `CaffeinateArgumentsTests`, `TransitionPlannerTests` | AC-8 |
| [assertion-flags.feature](assertion-flags.feature) | `CaffeinateArgumentsTests` | AC-1, AC-2 |
| [presets-and-custom-duration.feature](presets-and-custom-duration.feature) | `SettingsTests`, `DurationTests` | AC-1 |
| [countdown-formatting.feature](countdown-formatting.feature) | `DurationFormatterTests` | AC-12 |
| [url-scheme.feature](url-scheme.feature) | `AwakeRouteTests` | AC-11 |
| [launch-at-login.feature](launch-at-login.feature) | `LoginItemStatusTests`, `SettingsTests` | AC-9 |
| [low-battery-auto-off.feature](low-battery-auto-off.feature) | `BatteryPolicyTests` | AC-10 |
| [appearance.feature](appearance.feature) | `SettingsTests` | AC-13 |
| [update-check.feature](update-check.feature) | `UpdateCheckTests` | AC-14 |
| [global-hotkey.feature](global-hotkey.feature) | `HotkeyTests` | v0.2 (ADR 0017) |
| [triggers.feature](triggers.feature) | `TriggerPolicyTests`, `TriggerCoordinatorTests` | v0.2 (ADR 0016) |
| [in-app-updates.feature](in-app-updates.feature) | `UpdateScheduleTests`, `UpdateCheckTests` | v0.3 (ADR 0018) |
| (gate itself) | `CoverageManifestTests` + `coverage-gate.py`, over `logic-manifest.txt` | AC-15 |

## Test files and the logic they cover

| Test file | Logic file(s) under test |
|---|---|
| `TransitionPlannerTests.swift` | `TransitionPlanner.swift`, `AwakeState.swift` |
| `SessionControllerTests.swift` | `SessionController.swift` (+ fakes for all ports) |
| `CaffeinateArgumentsTests.swift` | `CaffeinateArguments.swift` |
| `DurationTests.swift` | `Duration.swift` |
| `DurationFormatterTests.swift` | `DurationFormatter.swift` |
| `AwakeRouteTests.swift` | `AwakeRoute.swift` |
| `SettingsTests.swift` | `Settings.swift` |
| `LoginItemStatusTests.swift` | `LoginItemStatus.swift` |
| `UpdateCheckTests.swift` | `UpdateCheck.swift` |
| `BatteryPolicyTests.swift` | `BatteryPolicy.swift` |
| `HotkeyTests.swift` | `Hotkey.swift` |
| `TriggerPolicyTests.swift` | `TriggerPolicy.swift` |
| `TriggerCoordinatorTests.swift` | `TriggerCoordinator.swift` |
| `UpdateScheduleTests.swift` | `UpdateSchedule.swift` |
| `CoverageManifestTests.swift` | the coverage boundary itself (`logic-manifest.txt` vs `Sources/`) |
