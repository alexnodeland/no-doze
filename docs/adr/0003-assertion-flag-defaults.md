# ADR 0003 — Assertion flags default `-d -i`; "allow display sleep" → `-i`; lid-closed (AC-only) → `+-s`

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0001](0001-caffeinate-subprocess-with-w-selfheal.md), [ADR 0012](0012-transition-planner-effect-plan.md), [ADR 0015](0015-honest-caffeinated-parity-framing.md)

## Context

NoDoze wraps `/usr/bin/caffeinate`, whose assertion behaviour is selected entirely by flags. The relevant flags and their empirically-verified semantics (macOS 26.5 / Darwin 25.5.0) are:

- `-d` — `PreventUserIdleDisplaySleep`: keeps the **display on**. While the display is forced on, the system cannot idle-sleep.
- `-i` — `PreventUserIdleSystemSleep`: keeps the **system** awake, but the **display may dim/sleep**, and the system may still sleep on lid-close or critical battery.
- `-s` — `PreventSystemSleep`: stronger lid-close deferral, but **valid only on AC power** — it is **inert on battery** (verified). It is the only flag that enables "stay awake with lid closed", and only while plugged in.
- `-m` (disk-idle) and `-u` (declare user active / turn display on) are niche and carry battery cost.

The user's mental model for a "keep awake" menu-bar app is "my screen stays on". The dominant open-source analog **KeepingYouAwake** defaults to `-i` only, which surprises users by letting the display sleep. A flag must therefore be chosen so the default matches intent, while still exposing the weaker and stronger modes for users who want them. A critical safety constraint: because `-s` is inert on battery, shipping it as a default would silently do nothing for battery users while implying a guarantee NoDoze cannot keep (the clamshell-on-battery limitation in [ADR 0015](0015-honest-caffeinated-parity-framing.md)).

## Decision

The default assertion set is **`-d -i`** (screen-on). `caffeinateArguments(flags:seconds:pid:)` builds argv from a pure `AssertionFlags` value with three named cases:

- `.fullyAwake` → `-d -i` (the default; screen-on, system awake).
- `.allowDisplaySleep` → `-i` (drops `-d`; system awake, display may dim/sleep). Selected by the "Allow display sleep" toggle.
- `.clamshellAC` → adds `-s` to the active set. Selected by the **"Keep awake with lid closed (AC-only)"** toggle, which is explicitly labelled "AC power only".

Concrete argv shapes (with a 30-minute timer and live PID `4242`):

- Default timed: `['-d','-i','-t','1800','-w','4242']`
- Allow-display-sleep timed: `['-i','-t','600','-w','4242']`
- Clamshell-AC: the argv additionally contains `'-s'`.

Indefinite mode omits `-t`; every argv always ends `-w <live PID>` ([ADR 0001](0001-caffeinate-subprocess-with-w-selfheal.md)). `-s` is **never** a default and is only ever present when the AC-only toggle is on. `-m` and `-u` are **deferred to a v2 "Advanced" section** and ship in no v1 code path.

## Alternatives considered

- **Default `-i` only (KeepingYouAwake's default).** Rejected: the display sleeps while the system stays awake, contradicting the "keep awake" mental model and producing "my screen went dark" surprise.
- **Default `-d -i -s` (always-on clamshell).** Rejected: `-s` is inert on battery, so it would do nothing for battery users while implying a clamshell guarantee NoDoze cannot keep; it also requires AC and muddies the safe default.
- **Expose `-m` / `-u` in v1.** Rejected as scope: niche, battery-costly, and untested against real workflows. Deferred to a v2 Advanced section with AC-only labelling where relevant.
- **A single "stronger/weaker" slider instead of named toggles.** Rejected: it obscures the load-bearing AC-only caveat of `-s`; explicit per-flag toggles let the UI label the constraint precisely.

## Consequences

### Positive
- The out-of-box behaviour ("screen stays on") matches what a user expects from a "keep awake" click.
- All flag selection is pure: each `AssertionFlags` case maps to an exact argv branch in `caffeinateArguments`, fully covered by `CaffeinateArgumentsTests` under the 100% gate.
- The AC-only toggle gives the honest best-effort answer to clamshell, with the constraint stated in its label rather than hidden.

### Negative / trade-offs
- `-d -i` keeps the display lit, which costs more battery than `-i` only; users who want lower draw must opt into "Allow display sleep".
- The AC-only toggle still cannot keep a Mac awake with the lid closed on battery — no flag can. This limitation is surfaced, not faked ([ADR 0015](0015-honest-caffeinated-parity-framing.md)).

### Follow-ups
- Implies `CaffeinateArgumentsTests` cover every flag permutation (`-d -i`, `-i`, `+-s`) to exact argv, plus the `-t`-present/`-t`-absent paths, each ending `-w <pid>`.
- v2 Advanced section to introduce `-m` (disk-idle) and `-u` (turn display on) behind explicit toggles with AC-only labelling where applicable.
- No default ever emits `-s`; a `CoverageManifestTests`-adjacent assertion can pin that the default `AssertionFlags` produces `-d -i` and nothing stronger.
