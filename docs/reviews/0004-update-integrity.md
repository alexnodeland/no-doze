# Review 0004 — Update integrity, and a broken button

- **Date:** 2026-07-28
- **Scope:** the three items [review 0003](0003-closing-the-open-list.md) left open
- **Baseline:** v0.4.0 shipped; 248 tests, 18 logic files at 100%

Three items were outstanding after v0.4.0. Two are now fixed. The third cannot be
fixed from inside the repository, and this review says so plainly rather than leaving
it to look unfinished.

---

## F25 — "Check Now" could answer from cache · **fixed**

Reported from the field: after v0.4.0 was published, clicking **Check Now** on a
v0.3.1 install reported no update.

The proximate cause was timing — the click landed before the release finished
building, and "up to date" was correct at that moment. But investigating it surfaced
a real defect underneath. GitHub serves the releases endpoint with:

```
cache-control: public, max-age=60
```

`ReleaseChecker` used `URLSession.shared` with the default cache policy, so **any
check within 60 seconds of a previous one was answered from the HTTP cache without a
network round-trip.** Click once just before a release publishes and again just after,
and the second click silently replays the stale answer. That is indistinguishable from
a broken button, and it is exactly the moment a user is most likely to click twice.

**Fixed.** `UpdateCheckTrigger` (covered) distinguishes a user press from the daily
poll; the former sets `.reloadIgnoringLocalCacheData`. The daily poll stays
cache-friendly, since nothing is waiting on it.

Worth noting the shape of this bug: it is invisible to every test that stubs the
network, because it lives in the *policy passed to* URLSession rather than in any
branch of ours. What caught it was a person clicking a button and saying "that didn't
work" — which no amount of coverage substitutes for.

## F26 — Updates were verified for integrity but not authenticity · **fixed (mechanism), pending activation**

v0.4.0 added SHA-256 digest verification. Review 0003 was explicit that this is
integrity and not authenticity: the digest and the payload share an origin, so anyone
who can publish a release can publish a matching pair.

The full Ed25519 path now exists:

| Piece | Where | Covered |
|---|---|---|
| Is a signature required? What does each failure mean? | `UpdateSignature` | ✅ 100% |
| Fetch the detached `.sig`, run CryptoKit's verifier | `SignatureFetcher` (shim) | — |
| Sign the asset digest at release time | `release.yml`, gated on `UPDATE_SIGNING_KEY` | — |
| Generate the keypair | `scripts/generate-signing-key.sh` | — |

Verified end to end at the crypto layer before wiring it in: the keygen script emits a
32-byte raw public key in exactly the form `Curve25519.Signing.PublicKey(rawRepresentation:)`
expects, `openssl pkeyutl -sign -rawin` produces a 64-byte signature over the digest,
and reconstructing the SPKI header around the raw key verifies it —
`Signature Verified Successfully`.

**The design decision worth recording** is that enforcement fails *open* on an
un-activated build and *closed* thereafter, and that this is safe only because of
which direction it fails in. A build with no compiled-in key installs on the digest
alone, exactly as v0.4.0 does. A build *with* a key can never be argued out of
enforcing, because the key is already on the user's disk — an attacker who controls
the release feed cannot reach back and remove it. So enforcement is a property of the
installed version, and every version shipped after activation enforces.

**Still pending: the key itself.** Generating it, storing the private half, and
committing the public half are maintainer actions — see
[MAINTAINER-SETUP.md](../MAINTAINER-SETUP.md). Two consequences are called out there
because they are easy to walk into: the first signed release must actually be signed,
and losing the private key bricks updates for everyone already running an enforcing
build.

## F27 — Releases are unsigned and un-notarized · **cannot be fixed here**

This needs an Apple Developer Program membership and a Developer ID certificate.
Gatekeeper trusts Apple's chain and nothing else, so there is no repository-side
workaround; users downloading manually will keep needing `xattr -cr` until the
credentials exist. (Homebrew cask users are unaffected.)

`release.yml` already implements the whole path — certificate import, `notarytool`
submission, stapling, re-zipping — gated on the secrets. What this review adds is the
exact list of secrets and the honest caveat that **the path has never executed**,
because the secrets have never existed. It is written to the documented shape of the
tools; the first release after activation is its first real run.

---

## A note on the shim audit

Adding signature verification pushed `UpdateInstaller` from 5 branch points to 12.
The audit refused it, correctly.

The first response was to lift the decisions into `UpdateSignature.require` — 12 → 9.
Still over. The second was structural, and better: fetching a signature and calling
CryptoKit is not the job of the file that swaps an app bundle, so it moved to
`SignatureFetcher`. `UpdateInstaller` returned to 5, unchanged from before this work.

Then `SignatureFetcher` measured 4 against a budget of 3 — and that turned out to be
the tool's fault, not the file's. The regex counted `for` in
`isValidSignature(signature, for: message)`: a Swift **argument label**, not a loop.
Every branch keyword now carries a negative lookahead for a following colon. Without
that, the honest-looking move would have been to raise a budget for a construct that
does not branch at all — a good illustration of why a ratchet needs to be right before
it is trusted.

---

## Result

| | after 0003 | after 0004 |
|---|---|---|
| Tests | 248 | 268 |
| Logic files at 100% | 18 | **19** |
| Update integrity | digest | digest |
| Update authenticity | none | **signature path built, awaiting a key** |
| "Check Now" | could serve a 60s-stale cache | **always hits the network** |

`just check` passes.

## Still open

**Update signing was activated immediately after this review** — the key was
generated, `UPDATE_SIGNING_KEY` set, and the public key committed, so v0.5.0 is the
first signed release and every build from it onward enforces.

One item remains, and it is not a code change:

1. **Notarization.** Needs an Apple Developer Program membership and a Developer ID
   certificate — see [MAINTAINER-SETUP.md](../MAINTAINER-SETUP.md). Until then manual
   downloads need `xattr -cr`; Homebrew cask users are unaffected.
