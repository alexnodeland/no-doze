<p align="center">
  <img src="docs/site/icon.png" width="128" alt="NoDoze icon">
</p>

<h1 align="center">NoDoze</h1>

<p align="center">
  A free, open-source macOS menu-bar app that keeps your Mac awake — for a preset duration or indefinitely — by wrapping the native <code>caffeinate</code> command. It will never leave a stray power assertion running after it quits, never drift its countdown across sleep, and never claim your Mac is awake when it isn't.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-blue" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6%2B-orange" alt="Swift 6+">
  <img src="https://img.shields.io/badge/coverage-100%25%20logic-brightgreen" alt="100% logic coverage">
  <a href="https://github.com/alexnodeland/no-doze/releases/latest"><img src="https://img.shields.io/github/v/release/alexnodeland/no-doze" alt="Release"></a>
  <a href="https://alexnodeland.github.io/no-doze/"><img src="https://img.shields.io/badge/docs-website-blue" alt="Docs"></a>
</p>

> **One honest limitation up front:** like every `caffeinate`-based tool, NoDoze **cannot keep a Mac awake with the lid closed while on battery** — macOS only allows that on AC power. NoDoze offers an explicitly **AC-only** "keep awake with the lid closed" toggle (it adds `caffeinate -s`), and is upfront that it does nothing on battery. Everything else — idle-sleep prevention for the display and system — works regardless of power source.

## ✨ Features

☕️ **Stay awake** — Keep your Mac awake **indefinitely**, for one of your **quick durations**, or for a **custom** duration, from a menu-bar popover with a **live countdown**. One click to stop; **add time** to a running session (capped at 24 hours).

⏳ **Your durations, not ours** — The quick-duration pills are yours to edit: start from the 5 / 10 / 15 / 30 min, 1 / 2 / 4 hr defaults, then add, remove, or reset them in Settings.

🛡️ **Safe by construction** — Every `caffeinate` is spawned with `-w <NoDoze's PID>`, so if NoDoze ever crashes or is force-quit, macOS releases the assertion within ~2 seconds. No orphaned process keeping your Mac awake until reboot.

⏱️ **Correct across sleep** — The countdown is driven by a **monotonic clock** that survives system sleep and is immune to clock changes (NTP, DST, manual). When the Mac wakes, NoDoze reconciles and respawns with the corrected time remaining.

🔋 **Low-battery auto-off** — Turns itself off when the battery gets low (with hysteresis so it doesn't flap at the threshold).

🖥️ **Display control** — Keep the screen on (default) or allow the display to sleep while the system stays awake. Optionally keep disks spun up too.

⌨️ **Global hotkey** — Toggle awake from anywhere with **⌃⌥D** (configurable on/off).

🎬 **Automatic triggers** — Keep awake automatically while a chosen app is running (e.g. your editor or video call) or while an external display is connected. Manual control always wins.

🔗 **Scriptable** — Drive it from Terminal, Shortcuts, Raycast, or anywhere with `nodoze://` URLs: `start?minutes=30`, `start` (indefinite), `stop`, `toggle`, `extend?minutes=15`.

⬆️ **In-app updates** — Checks daily, notifies you when a new version is out, and installs it with one click (**Update & Relaunch**) — no hunting the Releases page. Optional fully-automatic install. Every download is verified against the SHA-256 digest GitHub publishes **and an Ed25519 signature**, and refused if either fails.

⚙️ **Native & tidy** — Launch at login, light/dark/system appearance, expiry notification. Runs as a pure menu-bar agent with no Dock icon.

## 📦 Install

### Homebrew (recommended)

```bash
brew tap alexnodeland/tap
brew install --cask no-doze
```

### Manual download

1. Download `NoDoze-vX.Y.Z.zip` from the [Releases page](https://github.com/alexnodeland/no-doze/releases/latest).
2. Extract and drag `NoDoze.app` to `/Applications`.
3. If unsigned: `xattr -cr /Applications/NoDoze.app`, then launch.

Runs natively on Apple Silicon and Intel Macs (macOS 26+).

## 🔗 URL scheme

```bash
open "nodoze://start?minutes=30"   # Keep awake for 30 minutes
open "nodoze://start"              # Keep awake indefinitely
open "nodoze://extend?minutes=15"  # Add 15 minutes to a running session
open "nodoze://stop"               # Stop
open "nodoze://toggle"             # Toggle (indefinite when starting)
```

## 🛠 Development

NoDoze is **specification-first** and **test-driven**. The ground truth is
[`docs/rfcs/0001-nodoze.md`](docs/rfcs/0001-nodoze.md), the decisions are in
[`docs/adr/`](docs/adr/), and behaviour is Gherkin in [`docs/acceptance/`](docs/acceptance/).

```bash
just setup     # Install just + tools (SwiftLint, swift-format, Lefthook) and git hooks
just build     # Dev build → build/NoDoze.app
just test      # Run unit tests
just coverage  # Tests + the hard 100% coverage gate on the logic layer
just check     # Full CI gate: lint + format + tests + coverage
```

The logic layer carries a **hard 100% region/line/function coverage gate** enforced in
CI. Impure I/O is isolated behind ports so the core stays pure, deterministic, and
fully testable — see [`CLAUDE.md`](CLAUDE.md) and
[ADR 0006](docs/adr/0006-hundred-percent-coverage-gate.md).

## 🔐 Maintainers

Ed25519 **update signing** is active as of v0.5.0. Apple **notarization** is built but
inactive pending a Developer ID.

**Where the update signing private key lives, and how to recover it:**
[`docs/MAINTAINER-SETUP.md`](docs/MAINTAINER-SETUP.md) — read that first if you ever
need the key back.

## 🤝 Contributing

See [`.github/CONTRIBUTING.md`](.github/CONTRIBUTING.md).

## 📄 License

MIT © alexnodeland
