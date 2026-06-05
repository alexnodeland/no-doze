# ADR 0001 — Engine is a `caffeinate` subprocess with `-w <ownPID>` self-heal

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0002](0002-monotonic-authoritative-timing.md), [ADR 0003](0003-assertion-flag-defaults.md), [ADR 0012](0012-transition-planner-effect-plan.md), [ADR 0013](0013-spawn-before-kill-handoff.md)

## Context

NoDoze must keep a Mac awake. macOS already ships the canonical tool for this — `caffeinate(8)` — which creates IOKit power-management assertions and holds them until it exits. Re-implementing assertion management directly against IOKit would duplicate work Apple maintains and broaden NoDoze's surface against private behaviour; wrapping `caffeinate` is the proven, minimal path. The established open-source analog **KeepingYouAwake** does exactly this: `NSTask` → `/usr/bin/caffeinate` with `[-i | -di]`, optional `[-t N]`, **always** `[-w ownPID]`, a `terminationHandler` to sync the UI, and `terminate()` (SIGTERM) to stop early. `NSTask` is `Foundation.Process`, so this maps 1:1 to Swift.

The central hazard is orphaning. Three behaviours were verified empirically on macOS 26.5 (Darwin 25.5.0) and are load-bearing here:

1. **Orphan hazard.** A spawned `caffeinate` survives its parent being `kill -9`'d: it reparents to `launchd` (PPID 1) and keeps asserting **forever**. A naive wrapper that crashes leaves the Mac awake until the next reboot.
2. **`-w <pid>` is the self-heal.** `caffeinate -d -i -w <appPID>` works **without** a utility argument, does not block the foreground, and auto-releases + exits ~1–2 s after `<appPID>` dies. `pmset -g assertions` shows `caffeinate asserting on behalf of Process ID <appPID>`. **Caveat:** if `<pid>` does not exist at launch, `caffeinate` exits *immediately* with no assertion held.
3. **`-t` and `-w` compose as logical OR.** `caffeinate -i -t 3 -w <livePID>` exits at the timeout **and** would exit early if the watched PID died — whichever comes first. The man page's "`-t` is not used when a utility is invoked" does not apply to `-w`.

These facts force two non-negotiables: the watched PID must be our own **live** PID, and the argv must be built deterministically so it can be asserted under test.

## Decision

NoDoze's sleep-prevention engine is `/usr/bin/caffeinate` run as a `Foundation.Process` subprocess, accessed only through the `SleepPreventing` port. The real implementation is `CaffeinateEngine` (an excluded io-shim); tests use `FakeEngine`. The port exposes `start(arguments:) -> Bool` (the `Bool` confirms a live start — see [ADR 0013](0013-spawn-before-kill-handoff.md)), a settable `terminationHandler`, and `stop()` (SIGTERM, with the handler nil'd first).

Every spawned argv **always ends with `-w <ProcessInfo.processInfo.processIdentifier>`**, read **live at spawn and never cached**. If NoDoze crashes or is force-quit, the kernel auto-releases the assertion ~1–2 s after our PID dies — making an orphaned, forever-on assertion impossible by construction.

The argv is produced by the pure, in-coverage function `caffeinateArguments(flags:seconds:pid:) -> [String]` in `CaffeinateArguments.swift`. The shim contains **no argv logic** — it receives a `[String]` and execs it. Indefinite mode omits `-t` (`['-d','-i','-w','<pid>']`); timed mode includes it (`['-d','-i','-t','<sec>','-w','<pid>']`). Flags come from `AssertionFlags` ([ADR 0003](0003-assertion-flag-defaults.md)); the `-w <pid>` suffix is invariant across every mode. The `TransitionPlanner` emits the `spawn(argv:epoch:)` effect carrying this argv ([ADR 0012](0012-transition-planner-effect-plan.md)), so spawn ordering and handoff stay in the 100%-covered core.

## Alternatives considered

- **Direct IOKit assertions (`IOPMAssertionCreateWithName`).** Rejected: duplicates Apple-maintained behaviour, loses `caffeinate`'s tested OR-semantics of `-t`/`-w`, and gains no capability NoDoze needs in v1.
- **Spawn `caffeinate` without `-w` and SIGTERM it on quit.** Rejected: the empirically-verified orphan hazard — a crash or force-quit leaves an assertion that survives to the next reboot.
- **Cache the PID once at app launch.** Rejected: needlessly fragile; reading `ProcessInfo` live at every spawn is free and removes a class of stale-PID bugs.
- **Pass `caffeinate` a long-lived `sleep` utility argument instead of `-w`.** Rejected: blocks/forks awkwardly and forfeits the clean self-heal-on-parent-death that `-w <ownPID>` gives.

## Consequences

### Positive
- Orphaned assertions are impossible by construction; the kernel self-heals on app death within ~1–2 s.
- The engine reuses Apple's maintained, well-understood `caffeinate` semantics.
- Argv is pure and deterministic, so exact spawn arguments are unit-asserted without spawning a real process (which would literally keep CI awake).
- Follows the proven KeepingYouAwake pattern, reducing novel-design risk.

### Negative / trade-offs
- A ~1–2 s window exists after a crash before the kernel releases the assertion; acceptable versus a forever-leak.
- If `caffeinate`'s undocumented `-w` behaviour changes in a future macOS, the self-heal weakens — mitigated by empirical verification and the start-confirmation in [ADR 0013](0013-spawn-before-kill-handoff.md).
- Bounded by `caffeinate`'s capabilities: it cannot keep a Mac awake lid-closed on battery (see [RFC 0001](../rfcs/0001-nodoze.md) §6.4).

### Follow-ups
- `caffeinateArguments()` gets exhaustive per-flag and indefinite-vs-timed argv tests in `CaffeinateArgumentsTests.swift`; every spawn argv is asserted to end with `-w <pid>`.
- The `-t` timing semantics across real sleep are handled by [ADR 0002](0002-monotonic-authoritative-timing.md) (monotonic-authoritative timing + `didWake` reconcile/respawn).
- Start-confirmation (engine exits immediately at spawn ⇒ never show "awake") is specified in [ADR 0013](0013-spawn-before-kill-handoff.md).
