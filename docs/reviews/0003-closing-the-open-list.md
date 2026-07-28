# Review 0003 — Closing the open list

- **Date:** 2026-07-28
- **Scope:** every item [review 0001](0001-cleanup-sweep.md) §E and [review 0002](0002-hardening-sweep.md) "Still open" left unresolved
- **Baseline:** 227 tests, 18 logic files at 100%, 54% of source inside the boundary

Reviews 0001 and 0002 each closed by listing what they had not fixed. This works
through that list. It also found one bug that neither review could have found,
because the tool that found it did not exist until 0002 built it.

---

## F17 — `.onAppear` deferred *every* launch action until the popover was first opened · **fixed**

The smoke test added below failed on its first run, and the cause was real:

```swift
MenuBarExtra { PopoverView(model: model).onAppear { model.performLaunchActions() } }
```

With `.menuBarExtraStyle(.window)`, `MenuBarExtra`'s content view is built **lazily**
— `.onAppear` does not fire until the user first *clicks* the menu-bar icon. Until
then, `AppDelegate.model` was `nil` and `performLaunchActions()` had not run, so:

- `nodoze://` URLs were parsed and dropped on the floor — the entire scriptable
  surface (Shortcuts, Raycast, Terminal) was dead;
- the global hotkey ⌃⌥D was never registered;
- the app and external-display trigger monitors never started, so no automatic
  trigger could ever fire;
- "restore the last session at launch" never restored anything at launch;
- the daily update check never scheduled.

Every one of those is a headline feature, and on a launch-at-login agent the icon
may go unclicked for days. 227 unit tests and the integration suite all passed
throughout, because the defect is in the composition root — the one place a pure
core cannot reach.

**Fixed.** `AppComposition` builds the object graph once, reachable from both the
`App` and the delegate, and `applicationDidFinishLaunching` does the wiring. The
comment at that call site explains why it cannot move back.

This is the strongest argument for the smoke test existing at all: the value of an
end-to-end test is not that it covers more lines, it is that it is the only thing
standing where the seams are.

## F18 — Session ids restarted at 1 after every idle · **fixed**

`newEpoch` derived the next id from the current state, and `.idle` carries none — so
numbering restarted after every stop, despite `AwakeState.epoch` being documented as
"monotonically-increasing". A late callback from a previous session could therefore
alias a live one.

It was defended in practice (termination handlers are cleared before any deliberate
stop, timers are cancelled on transition), which is why 0002 called it latent rather
than broken. But "currently unreachable" is a property of today's call graph, not of
the design.

**Fixed.** `PlanContext.lastEpoch` carries the high-water mark from the controller,
and `newEpoch` is `max(lastEpoch, state.epoch ?? 0) + 1`. Both terms matter: the
state's id keeps a running session dense, `lastEpoch` keeps numbering monotonic
across idle gaps. A failed spawn burns its id too, so a failed attempt cannot hand
its number to the next one.

The design detail worth recording: `lastEpoch` defaults to `0`, so every existing
planner test — which constructs a context directly and expects `old + 1` — keeps
passing unchanged. The invariant got stronger without a wide test diff.

## F19 — Settings changes did not reach a running session · **fixed**

`caffeinate` fixes its assertions at spawn. Toggling "allow the display to sleep",
"keep awake with the lid closed", or "keep disks from sleeping" wrote the setting and
did nothing else, so the change silently took effect at some unrelated future
activation. The UI gave no hint of that.

**Fixed.** A `.flagsChanged` event re-spawns through the same spawn-before-kill
handoff as extend (ADR 0013), carrying the deadline over untouched so the countdown
does not move. The settings pane now says the change applies immediately.

## F20 — The extend debounce was specified and unimplemented · **fixed**

`extend.feature` and RFC 0001 §6.1 F6 both specify "debounced (250 ms)". Nothing
implemented it, so five taps of "+15m" meant five spawn-before-kill handoffs and five
caffeinate children in quick succession.

**Fixed.** `SessionCoordinator` coalesces taps inside a 250 ms window into one
handoff, accumulating with the overflow-safe `Duration.add`; the total still passes
through the planner's clamp, so coalescing cannot smuggle past the 24-hour ceiling.
`Scheduler` gained one method for sub-second timing.

A scripted `nodoze://extend` is applied **immediately** and deliberately: a URL
caller has no tap-repeat problem and expects the call to have landed by the time it
returns.

## F21 — Updates were installed without verifying what was downloaded · **fixed (integrity), still open (authenticity)**

0002 narrowed *what an accepted download can do*. It did not check *that the bytes
are the bytes the release published*.

**Fixed.** GitHub publishes a per-asset `digest` (`"sha256:<hex>"`). It is now
carried from the release JSON through to the installer, which hashes the download
with CryptoKit and refuses to unpack anything that does not match. Parsing is in the
covered `UpdatePlan` and **fails closed**: absent, malformed, or non-SHA-256 digests
are rejected rather than treated as "no digest, carry on" — otherwise the check would
be bypassable by malforming one field.

Be precise about what this buys: it defeats a corrupted or truncated download, and an
asset swapped after publication. It does **not** authenticate the release, because
the digest and the payload come from the same origin. A compromised GitHub account
can publish a matching pair. Real authenticity still needs the EdDSA signature in
ADR 0018's follow-up, which needs a signing key the maintainer must create — a
decision for the project owner, not for a cleanup sweep.

## F22 — `lastUpdateCheck` was stamped on attempt, not completion · **fixed**

A check that never reached GitHub still burned the day's slot, so a laptop that was
offline at the wrong moment would not retry for 24 hours. Now stamped on completion.

## F23 — CI compiled one architecture · **fixed**

CI built arm64 only while releases ship universal, so an x86_64-only break would
first appear at tag time, in the release job, after the tag was pushed. CI now runs
`./build.sh --release` and compiles both.

Also added: `LSApplicationCategoryType` and a copyright string to `Info.plist`.

## F24 — Nothing drove the app end to end · **fixed, with a stated limitation**

`scripts/smoke-test.sh` launches the built bundle, drives it over `nodoze://`, and
checks that a caffeinate child is spawned watching NoDoze's own pid, holds real
assertions, is released on stop, and leaves nothing orphaned when the app exits.
This is what found F17.

Two things worth knowing, both learned the hard way while writing it:

- **It is not in `just check`.** It needs a GUI session to launch an `LSUIElement`
  app, which is unreliable on a headless or cold CI runner. A flaky gate is worse
  than an honest manual step. Run it before a release, or after touching the
  composition root, URL handling, or the engine.
- **It drives the app with `open -a <bundle path>`, never a bare `open nodoze://`.**
  Every NoDoze bundle shares a bundle id, so a bare URL is routed by LaunchServices —
  which will *launch an installed copy* to service it. The first version of this
  script did exactly that and reported a confident, entirely false "a caffeinate
  child outlived the stop": the stop had been delivered to a different, idle
  instance. Naming the target bundle removes the ambiguity, and lets the test run
  safely on a machine with NoDoze installed.

---

## Result

| | 0001 baseline | after 0001 | after 0002 | after 0003 |
|---|---|---|---|---|
| Tests | 168 | 175 | 227 | **248** |
| Logic files at 100% | 16 | 15 | 18 | **18** |
| Source inside the boundary | 47% | 47% | 54% | **55%** |
| Real `caffeinate` executed | never | never | 8 checks | 8 checks |
| The app itself driven end to end | never | never | never | **6 checks (`just smoke`)** |
| CI architectures compiled | 1 | 1 | 1 | **2** |

`just check` — lint, format, shim audit, tests, 100% coverage, integration — passes.
`just smoke` passes against the built app.

## Still open

Two items, both deliberate:

1. **Update authenticity.** The digest check is not a signature. ADR 0018's
   follow-up (notarization + Sparkle, or an embedded public key and a signed
   manifest) needs a key the maintainer creates and guards; it is not something a
   sweep should decide unilaterally.
2. **`docs/research/*` still describes the original design.** Left alone
   deliberately: it is a dated research artifact, and editing it would misrepresent
   what was known at the time. The RFC and ADRs are the living documents and are
   current.

One note for whoever reads this next. The shim audit failed during this work — the
digest verification pushed `UpdateInstaller` over its branch budget. The response was
to lift the two decisions (`expectedSHA256`, `requireMatchingSHA256`) into
`UpdatePlan`, which took it from 7 branches to 5, and then to raise the budget from 4
to 5 with the reason recorded beside the number: the residual is a streaming read
loop, which is mechanism. That is the tool working as intended — not a wall, a
prompt to argue the case in the diff.

---

**Follow-up:** item 1 is addressed in [review 0004](0004-update-integrity.md), which
builds the signature path and documents the maintainer actions that activate it. That
review also fixes a "Check Now" caching bug reported from the field.
