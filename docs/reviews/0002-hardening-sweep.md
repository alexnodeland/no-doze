# Review 0002 — Hardening sweep

- **Date:** 2026-07-28
- **Scope:** the four gaps [review 0001](0001-cleanup-sweep.md) identified but did not close
- **Baseline:** 175 tests, 15 logic files at 100%, 47% of source inside the boundary

Review 0001 fixed what was *claimed but absent*. It closed by naming what was still
weak, and the honest verdict was "not air-tight". This closes three of those and
narrows the fourth.

The connecting idea: **a coverage number can only be as honest as its boundary, and
a boundary is only honest if something enforces both sides of it.** 0001 made the
boundary's membership enforceable. This makes the excluded side enforceable, and adds
the one check no amount of coverage could ever substitute for.

---

## F13 — The riskiest ordering logic was on the excluded side · **fixed**

This was a criticism of review 0001's own work. It fixed a real ordering hazard in
`AppViewModel.toggle()` — trigger bookkeeping had to be settled before the controller
ran, or a hotkey toggle-off would undo itself — and then left the fix in a file the
gate does not measure. The most subtle logic in the app was verified by reasoning.

The intent layer now lives in **`SessionCoordinator`** (in coverage, Foundation only),
which owns when to touch the controller and how manual control and automatic triggers
resolve against each other. `AppViewModel` is a mirror: it forwards intents and
republishes state, and holds no ordering knowledge. `SessionDisplay` /
`MenuBarPresentation` took the state-to-glyph and VoiceOver-string decisions out of
the view bodies, and `UpdateCheck.outcome` took the post-fetch decision out of the
view model.

Two properties now have tests instead of arguments:

- a manual stop or hotkey toggle-off is **not undone** by the trigger re-evaluation it
  itself causes;
- an expiring session **hands back** to a still-standing trigger, while a low-battery
  auto-off **does not** — which holds because `.fireEnded` is planned for expiry and
  engine death and never for auto-off.

One structural fix came out of writing them. `.fireEnded` was applied mid-effect-list,
*before* the state commit, so any listener reacting to a session ending observed the
state being replaced rather than the idle one. Review 0001 worked around that with a
`Task { @MainActor }` hop — correct, but load-bearing and invisible.
`SessionController` now delivers `onSessionEnded` after `commit`, so the ordering is
right by construction and the hop is gone.

## F14 — Nothing ever ran `caffeinate` · **fixed**

Every test in the repo ran against fakes. The planner's *intent* was proven
exhaustively and its *effect* not at all: nothing checked that the argv is accepted,
that `-d`/`-i` hold what they claim, or that `-w <pid>` releases everything when the
watched process dies — which is the whole of NoDoze's crash-safety promise, the
loudest claim in its README, and the reason ADR 0001 chose this design.

**`scripts/integration-test.sh`** runs the real binary and reads real assertions out
of `pmset -g assertions`, scoped by pid so other caffeinate processes on the machine
(or a CI runner's own) cannot influence the result. Eight checks in about four
seconds; it always kills what it spawns. `just integration`, and part of `just check`
and CI.

It establishes, against the real system:

- `-d -i` really holds both `PreventUserIdleDisplaySleep` and `PreventUserIdleSystemSleep`;
- **SIGKILL** of the watched process — a force-quit or crash, the exact case a naive
  wrapper leaks — makes caffeinate exit within 5s leaving no assertion behind;
- dropping `-d` really does leave the display free to sleep;
- `-t` really releases on its own.

Worth being precise about what this is not: it validates the *environmental
assumptions*, not the app end-to-end. Nothing here drives NoDoze's UI.

## F15 — The shim rule was prose, and had already been broken · **fixed**

The gate's honesty argument is "the shims are zero-branch effect interpreters". Every
ADR that leans on it calls this "the shim-audit rule". Nothing checked it, and it had
already been violated: `PowerObserver.snapshot()` was doing real arithmetic and
edge-case handling — a divide-by-zero guard and an unclamped percentage that could
hand the threshold comparison a value above 100 (real batteries report that while
charging).

**`scripts/shim-audit.py`** counts branch points per shim against a recorded budget
and fails when one grows. Deliberately a budget rather than a ban: a shim legitimately
needs a `guard let` to unwrap a system API. What it must not do is accumulate them.
When it fails, the fix is to lift the decision — and the script says so.

Three decisions were lifted in the process:

| Was | Now (covered) |
|---|---|
| `PowerObserver.snapshot()` arithmetic | `BatterySnapshot.fromPowerSource` — divide-by-zero guard, 0…100 clamp |
| `HotkeyManager.carbonModifiers` | `Hotkey.mask(command:option:control:shift:)` — Carbon supplies the bits, we do the mapping |
| `UpdateInstaller`'s inline shell script | `UpdatePlan` — see below |

Verified by regrowing a branch in `Notifier.swift` and watching the audit fail.

## F16 — The installer built `rm -rf` by string interpolation, untested · **narrowed**

`UpdateInstaller` is the most destructive code in the app: it replaces the running
bundle and `rm -rf`s the old one, via a bash script assembled inline at the point of
use, entirely outside the boundary. ADR 0018 described it as "pure mechanism, with the
decisions lifted" — which was not true of that file.

Its decisions moved into **`UpdatePlan`** (covered):

- `validateDownload` — `https` only, from a short allowlist of GitHub hosts, path
  ending `.zip`, checked *before* anything is fetched. Tested against lookalike hosts
  (`github.com.evil.example`), `file://`, plain HTTP, and non-zip payloads.
- `isShellSafePath` — the installer refuses to build a command from any path
  containing a quote, backtick, `$`, or shell metacharacter, rather than assuming
  bundle paths are always tame.
- `swapScript` — the command is a value, with a test asserting the wait-for-exit
  precedes the destructive step.

**Narrowed, not closed.** Integrity still rests on HTTPS + GitHub rather than an
EdDSA signature. ADR 0018 documents that as a deliberate trade-off pending
notarization and Sparkle, and this sweep does not change it. These checks constrain
what an accepted download can *do*; they do not authenticate *what it is*. That
distinction is now stated in the ADR rather than implied.

---

## Result

| | 0001 baseline | After 0001 | After 0002 |
|---|---|---|---|
| Tests | 168 | 175 | 227 |
| Logic files at 100% | 16 | 15 | 18 |
| Source inside the boundary | 47% | 47% | 54% |
| `AppViewModel` | 319 lines, holds ordering logic | 309 lines, holds ordering logic | 277 lines, holds none |
| Excluded side enforced | no | no | branch budget per shim |
| Real `caffeinate` ever executed | never | never | 8 checks per `just check` |

`just check` is now lint → format → shim audit → tests → 100% coverage → integration.

## Still open

Named honestly, so the next reader does not have to rediscover them:

1. **Update integrity is unsigned.** The one real security gap. ADR 0018's follow-up.
2. **Epochs restart at 1 after every idle.** `newEpoch` derives from the current
   state, which carries none when idle, so session ids are not globally monotonic
   despite the doc comment saying so. Currently harmless — termination handlers are
   cleared before any deliberate stop, and timers are cancelled — but it is a latent
   aliasing hazard that a future async callback path could reach. Making the
   controller hold a counter is a small change with a wide test diff; it wants its
   own commit, not a smuggled one.
3. **Settings do not apply to a running session** (from 0001, §E.1).
4. **The 250 ms extend debounce is specified and unimplemented** (from 0001, §E.4).
5. **CI runs one arch on one runner.** The universal binary is built at release time
   but never exercised on x86_64.
6. **No test drives the app end-to-end.** The integration test covers the environment;
   the views and the composition root are still verified only by running the app.

---

**Follow-up:** items 2–6 are closed in [review 0003](0003-closing-the-open-list.md),
which also found — via the end-to-end test in item 6 — that no launch action ran
until the popover was first opened.
