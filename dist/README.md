# Distribution

## Homebrew cask

[`Casks/no-doze.rb`](Casks/no-doze.rb) is the canonical source for the Homebrew
cask. To publish it, copy it into the tap repository:

```bash
cp dist/Casks/no-doze.rb ../homebrew-tap/Casks/no-doze.rb
# commit & push in alexnodeland/homebrew-tap
```

Then users install with:

```bash
brew tap alexnodeland/tap
brew install --cask no-doze
```

The cask uses `version :latest` + `sha256 :no_check` and points at
`releases/latest/download/NoDoze-universal.zip`, so it does **not** need updating
per release — the [Release workflow](../.github/workflows/release.yml) publishes a
stable-named `NoDoze-universal.zip` asset on every `v*` tag.

## Cutting a release

```bash
git tag v0.1.0 && git push origin v0.1.0    # triggers .github/workflows/release.yml
```

The workflow builds a signed + notarized universal binary (arm64 + x86_64) and
attaches both `NoDoze-<version>.zip` and `NoDoze-universal.zip` to the GitHub
Release. Signing/notarization is skipped gracefully if the `CODESIGN_IDENTITY` /
`NOTARIZE_*` secrets are absent (ad-hoc build).
