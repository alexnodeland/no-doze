# ADR 0018 — In-app updates: detect, notify, and assisted self-install

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md), [ADR 0009](0009-url-scheme-v1.md), [ADR 0011](0011-distribution-homebrew-cask.md)

## Context

v0.1/v0.2 could *detect* a newer release ("Check Now" → "Update available") but
offered no way to act on it, and never checked on its own. We need a real update
affordance and automatic checking.

The honest constraint: NoDoze ships **ad-hoc-signed** (no Apple Developer cert /
notarization — those secrets aren't set). A freshly-downloaded `.app` is quarantined,
and Gatekeeper blocks a quarantined, un-notarized app. So a *silent, zero-friction*
auto-install is not achievable yet — for **any** updater, including Sparkle.
However, NoDoze is **not sandboxed**, so it *can* strip the quarantine flag off the
new bundle itself, which makes a one-click in-app update genuinely work today.

## Decision

Split across the coverage boundary, as usual:

- **Pure, in-coverage:** `UpdateSchedule.isCheckDue(lastCheck:now:interval:)` (daily)
  and the existing synchronous `UpdateCheck.pickUpdate`. These decide *whether* to
  check and *whether* a release is an update.
- **Excluded shim `UpdateInstaller` (`UpdateInstalling` port):** downloads the release
  zip, unpacks with `ditto`, runs `xattr -cr` on the new bundle (allowed because we're
  unsandboxed), then spawns a **detached helper** that waits for this process to exit,
  swaps `NoDoze.app`, strips quarantine again, and relaunches. Decoupling the swap from
  the running process avoids replace-while-running races.
- **`AppViewModel` orchestration (excluded):** auto-checks on launch and on a daily
  timer (gated by `UpdateSchedule.isCheckDue` + the persisted `lastUpdateCheck`); on an
  available update it posts a notification and surfaces an **"Update & Relaunch"** button
  in both Settings and the popover. An opt-in **"install automatically"** setting runs
  the install without a click.

Auto-check is **on** by default; auto-*install* is **off** by default (an unprompted
relaunch is intrusive).

## Alternatives considered

- **Sparkle.** The eventual right answer for signed, delta, background updates — but it
  needs a vendored binary framework, an EdDSA key pair, an `appcast.xml` signed in CI,
  and (for friction-free installs) notarization. Deferred until the signing/notarization
  secrets exist; the `UpdateInstalling` port lets a `SparkleUpdateInstaller` drop in.
- **Open the download URL in a browser.** Simplest, but the worst UX — the user must
  unzip and drag manually. Rejected as the primary path (kept conceptually as a fallback).
- **Swap the bundle in-process before quitting.** Rejected: racy and fragile while the
  app is running; the detached-helper approach is the proven pattern.

## Consequences

### Positive
- A working one-click "Update & Relaunch" **today**, for the ad-hoc build, because the
  unsandboxed app strips its own quarantine.
- Automatic daily checks + notification; the scheduling decision is pure and 100%-covered.

### Negative / trade-offs
- Not yet silent/signed: integrity rests on HTTPS + GitHub, not an EdDSA signature, until
  Sparkle + notarization land. Documented plainly.
- The install shim (download/unzip/swap/relaunch) is excluded from coverage — it is pure
  mechanism, with the decisions lifted into the covered scheduler/picker.

### Follow-ups
- Add `CODESIGN_IDENTITY` + `NOTARIZE_*` secrets → notarized releases → drop in Sparkle
  (`SparkleUpdateInstaller`) for signed background updates with no Gatekeeper friction.

## Amendment (2026-07-28) — the installer's decisions are now covered

This ADR claimed the install shim is "pure mechanism, with the decisions lifted into
the covered scheduler/picker". That was not true of a file that built a shell script
containing `rm -rf` on the running app bundle by string interpolation, at the point of
use, with nothing testing it.

The mechanism (download, unzip, spawn) is unchanged and still excluded. The decisions
moved into the covered `UpdatePlan`:

- `validateDownload` — the payload must be `https`, from a short allowlist of GitHub
  hosts, and end in `.zip`, checked *before* anything is fetched.
- `isShellSafePath` — the installer refuses to build a command from any path
  containing a quote, backtick, `$`, or shell metacharacter, rather than assuming
  bundle paths are always tame.
- `swapScript` — the command is a value with a test asserting that the wait-for-exit
  precedes the destructive step.

This does **not** close the gap in "Negative / trade-offs" above: integrity still
rests on HTTPS + GitHub rather than an EdDSA signature. That remains the follow-up.
These changes narrow what an accepted download can do, they do not authenticate it.
