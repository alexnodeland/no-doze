# ADR 0011 — Distribution via Homebrew cask in `alexnodeland/homebrew-tap`

- **Status:** Accepted
- **Date:** 2026-06-05
- **Deciders:** alexnodeland
- **Related:** [RFC 0001](../rfcs/0001-nodoze.md); [ADR 0004](0004-pure-swiftc-build.md), [ADR 0010](0010-target-macos-26-liquid-glass.md)

## Context

NoDoze is an unsandboxed, menu-bar-only (`LSUIElement`) macOS app distributed outside the Mac App Store ([RFC 0001](../rfcs/0001-nodoze.md) §10). It targets a single OS floor — macOS 26.0 for Liquid Glass ([ADR 0010](0010-target-macos-26-liquid-glass.md)) — and ships as a universal binary built with pure `swiftc` ([ADR 0004](0004-pure-swiftc-build.md)). The distribution mechanism must give users a one-line install, keep them current without manual re-download, and not require the maintainer to hand-edit a checksum on every release.

Forces:

- Hand-maintaining `version` + `sha256` in a cask formula on every tag is error-prone and couples the formula to each release.
- Gatekeeper rejects unsigned/un-notarized apps with a hard "damaged" dialog; a free tool must not force users to run `xattr -cr`.
- The cask needs a stable, version-independent download URL so `version :latest` can resolve without a formula edit per release.

## Decision

NoDoze is distributed as the Homebrew cask **`no-doze`** in the tap **`alexnodeland/homebrew-tap`**. `Casks/no-doze.rb`:

```ruby
cask "no-doze" do
  version :latest
  sha256 :no_check

  url "https://github.com/alexnodeland/no-doze/releases/latest/download/NoDoze-universal.zip"
  name "NoDoze"
  desc "Free menu-bar caffeinate"
  homepage "https://github.com/alexnodeland/no-doze"

  app "NoDoze.app"

  zap trash: [
    "~/Library/Application Support/NoDoze",
    "~/Library/Preferences/com.alexnodeland.nodoze.plist",
  ]
end
```

`version :latest` + `sha256 :no_check` paired with the `releases/latest/download/` URL means the formula never changes per release. Install: `brew tap alexnodeland/homebrew-tap && brew install --cask no-doze`.

The cask depends on a **stable-named asset alongside the versioned one**. The tag-driven release workflow (`release.yml` on `v*` tags) produces both: it lipo-joins the arm64 and x86_64 builds into one universal binary, runs `codesign --options runtime` (Hardened Runtime, required for notarization), submits with `notarytool --wait` (blocks until the ticket resolves), then `stapler staple`s `NoDoze.app`. It uploads the stapled, zipped bundle twice to the GitHub Release: `NoDoze-<version>.zip` (immutable, for manual download) and `NoDoze-universal.zip` (the stable name the cask URL resolves through `releases/latest/download/`).

## Alternatives considered

- **Pinned `version` + computed `sha256` per release.** Standard cask form. Rejected: requires a formula commit on every tag and a checksum that must exactly match the asset; `version :latest`/`sha256 :no_check` over a stapled, notarized binary removes that maintenance and failure mode.
- **Mac App Store distribution.** Rejected in [RFC 0001](../rfcs/0001-nodoze.md) §2 (NG4): spawning `/usr/bin/caffeinate` and using `SMAppService` is simpler unsandboxed and matches the StatusBar reference.
- **Manual `.zip` download only.** Kept as a fallback ([RFC 0001](../rfcs/0001-nodoze.md) §10) but rejected as the primary path: no update story, and unsigned-style friction for users.
- **Sparkle in-app auto-update.** Deferred to v2 ([RFC 0001](../rfcs/0001-nodoze.md) NG5); the cask plus the v1 GitHub-Releases update *check* covers staying current without bundling an updater.

## Consequences

### Positive

- One-line install and `brew upgrade --cask no-doze` updates with zero formula churn.
- Notarization + stapling means Gatekeeper opens the app cleanly with no `xattr` workaround.
- `zap trash` gives users a clean, scriptable uninstall that removes app-support and prefs.
- A single universal asset serves both Apple-silicon and Intel Macs.

### Negative / trade-offs

- `sha256 :no_check` forgoes Homebrew's content-integrity check; trust rests on Apple notarization and GitHub release integrity instead.
- `version :latest` makes Homebrew report the app as "latest" rather than a concrete version; auditability of the installed version relies on the app's own About/update-check.
- The cask lives in a separate tap repo that must be tagged/maintained alongside `alexnodeland/no-doze`.
- The release path requires Apple Developer signing/notarization credentials (with an ad-hoc fallback per [RFC 0001](../rfcs/0001-nodoze.md) §9, which would not pass Gatekeeper cleanly).

### Follow-ups

- Document the clamshell-on-battery limitation and the cask install command on the docs site ([RFC 0001](../rfcs/0001-nodoze.md) §6.4, §9 Pages).
- v2 in-app Sparkle updates can layer on top without changing the cask contract.
- A release-workflow smoke step could assert both `NoDoze-<version>.zip` and `NoDoze-universal.zip` are present and stapled before publishing the Release.
