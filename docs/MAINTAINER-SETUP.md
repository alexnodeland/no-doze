# Maintainer setup

## 🔑 Where the update signing private key is, and how to get it back

Read this first; everything else in this file is background.

NoDoze has signed its updates since **v0.5.0**. The Ed25519 private key that does the
signing exists in **exactly two places, and there is no plaintext copy on disk**:

| Copy | Who uses it | Can you read it back? |
|---|---|---|
| macOS **login keychain** on the maintainer's Mac | you, for recovery and rotation | yes — command below |
| **`UPDATE_SIGNING_KEY`** repository secret | the release workflow, to sign each build | no — GitHub never reveals a secret once set |

### Getting it out of the keychain

```bash
security find-generic-password -a nodoze-update-signing \
  -s "NoDoze Update Signing Key (Ed25519 private)" -w | xxd -r -p > key.pem
```

`xxd -r -p` is **required, not cosmetic.** `security -w` hex-encodes any value that
contains newlines, so piping it straight to a file gives you a hex blob and OpenSSL
then fails with a misleading `unsupported ... EncryptedPrivateKeyInfo`. If you see
that error, you skipped the decode.

Check you got a real key:

```bash
openssl pkey -in key.pem -pubout -outform DER | tail -c 32 | base64
# must equal UpdateSignature.trustedPublicKeyBase64 in Sources/UpdateSignature.swift
```

The stored copy has no trailing newline — the keychain drops it. Harmless: PEM does
not require one, and the retrieved key has been verified to sign and verify against
the shipped public key.

**Delete `key.pem` when you are done with it.**

### If you lose both copies

In-app updates are **permanently broken** for every client on v0.5.0 or later. Those
builds carry the public key and refuse any update they cannot verify, and nothing
served over the network can change that — which is the property that makes signing
worth having. Recovery means shipping a new keypair and asking every existing user to
download and reinstall by hand.

So: if the keychain entry is the only copy you can still reach, export it and put it
somewhere durable now.

### Rotating the key

Generate a new pair (`./scripts/generate-signing-key.sh`), update both the
`UPDATE_SIGNING_KEY` secret and `UpdateSignature.trustedPublicKeyBase64`, and ship a
release. Clients update to that build using the **old** key, then enforce the new one
from there. Never change the public key without the matching secret in place — a
release signed by the wrong key is a release nobody can install.

---

## The two things only you can turn on

Everything else in NoDoze works out of the box. These two require credentials that
belong to a person, not a repository, so the code paths are built and inert until you
supply them. Both are safe to leave off; this document exists so "off" is a decision
rather than an oversight.

Neither can be done by a contributor or an agent working in the repo. Both take a few
minutes, once.

---

## 1. Update authenticity (Ed25519 signing) — ✅ ACTIVE since v0.5.0

> The key ceremony below has been completed. `UPDATE_SIGNING_KEY` is set, the public
> key is committed, and every release from v0.5.0 onward is signed. The instructions
> remain for reference and for key rotation.
>
> **Where the private key lives.** Two independent copies, no plaintext file:
>
> | Copy | Used by | Retrieve with |
> |---|---|---|
> | macOS login keychain | the maintainer, for recovery | see below |
> | `UPDATE_SIGNING_KEY` repo secret | the release workflow | write-only; GitHub never reveals it |
>
> ```bash
> security find-generic-password -a nodoze-update-signing \
>   -s "NoDoze Update Signing Key (Ed25519 private)" -w | xxd -r -p > key.pem
> ```
>
> The `xxd -r -p` is required, not optional: `security -w` hex-encodes any value
> containing newlines, so piping it straight to a file yields a hex blob that
> OpenSSL rejects with a misleading "unsupported ... EncryptedPrivateKeyInfo".
>
> The stored copy has no trailing newline (the keychain drops it). That is harmless
> — PEM does not require one, and the retrieved key has been verified to sign and
> verify correctly against the shipped public key.
>
> **If both copies are lost, in-app updates are permanently broken** for every
> client on v0.5.0 or later: they hold the public key and will refuse anything they
> cannot verify. Recovery would mean shipping a new key and asking every user to
> reinstall by hand.


**What is true today.** NoDoze verifies the SHA-256 digest GitHub publishes for the
release asset, and refuses to install anything that does not match, or that carries no
digest at all. That proves the bytes were not corrupted, truncated, or swapped after
publication.

**What is not.** It does not prove the release came from *you*. The digest and the
payload are served by the same origin, so anyone who can publish a release can publish
a matching pair — a compromised GitHub account, or a token with `contents: write`.
Closing that needs a signature made with a key GitHub never sees.

### Turning it on

```bash
./scripts/generate-signing-key.sh
```

It prints two things:

1. **A private key.** Store it as the repository secret `UPDATE_SIGNING_KEY`:
   ```bash
   gh secret set UPDATE_SIGNING_KEY < private-key.pem   # then delete the file
   ```
2. **A public key** (base64, 32 bytes). Paste it into
   `UpdateSignature.trustedPublicKeyBase64` in `Sources/UpdateSignature.swift` and
   commit it. It is public by design — it only verifies.

Then cut a release as usual. The workflow signs the asset's digest whenever the
secret exists, and publishes `NoDoze-universal.zip.sig` alongside the archive. Without
the secret, the release still builds and a CI warning records that it is unsigned.

### Two consequences to weigh before you do it

- **Enforcement is one-way, per installed version.** A build compiled with a public
  key requires a valid signature for every future update, and nothing served over the
  network can talk it out of that — the key is already on the user's disk. That is the
  point. It also means the first signed release must actually be signed, or clients
  running it will reject the *next* one.
- **Losing the private key bricks updates.** Every client already running a
  signature-enforcing build will refuse all subsequent updates, and those users will
  have to reinstall by hand. Back it up somewhere durable before you ship a build
  containing the public key.

There is no rush. The digest check is a real improvement on nothing, and the signing
step can be turned on at any later release.

---

## 2. Code signing and notarization (Developer ID) — ⏸ deliberately deferred

> **Decision (2026-07-28):** left inactive; there is no Apple Developer ID. This is a
> considered choice, not an oversight — do not re-raise it as a finding. Manual
> downloaders need `xattr -cr`; Homebrew cask users are unaffected. Revisit if and
> when a membership exists.


**What is true today.** Releases are ad-hoc signed. macOS Gatekeeper does not trust
ad-hoc signatures from the internet, so users who download manually must run:

```bash
xattr -cr /Applications/NoDoze.app
```

The Homebrew cask handles this for its users; manual downloaders hit the warning.

**What it needs.** An Apple Developer Program membership ($99/yr) and a Developer ID
Application certificate. This cannot be scripted around — Gatekeeper trusts Apple's
chain, and only Apple issues into it.

### Turning it on

Set four repository secrets:

| Secret | What it is |
|---|---|
| `APPLE_CERTIFICATE` | Developer ID Application cert, exported as `.p12`, base64-encoded |
| `APPLE_CERTIFICATE_PASSWORD` | the password you set on that `.p12` |
| `NOTARIZE_APPLE_ID` | the Apple ID that owns the membership |
| `NOTARIZE_PASSWORD` | an app-specific password for that Apple ID |
| `NOTARIZE_TEAM_ID` | your 10-character team identifier |
| `CODESIGN_IDENTITY` | e.g. `Developer ID Application: Your Name (TEAMID)` |

`release.yml` already imports the certificate, stores notarization credentials, signs
with the hardened runtime and the app's entitlements, submits to `notarytool`, waits,
staples the ticket, and re-zips. All of it is gated on the secrets being present.

**Caveat, stated plainly:** that path has never executed, because the secrets have
never existed. It is written to the documented shape of `notarytool` and `codesign`,
and its conditions were tightened so they cannot silently skip — but the first release
after you add the secrets is its first real run. Watch that one.

---

## Where this is tracked

- [ADR 0018](adr/0018-in-app-updates.md) — why in-app updates are shaped this way, and
  the signature follow-up.
- [ADR 0011](adr/0011-distribution-homebrew-cask.md) — the cask, which is why most
  users never see the Gatekeeper prompt.
- [Review 0004](reviews/0004-update-integrity.md) — the change that added digest
  verification and this signing path.
