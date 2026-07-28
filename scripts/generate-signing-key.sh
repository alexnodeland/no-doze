#!/bin/bash
# generate-signing-key.sh — create the Ed25519 keypair that signs NoDoze updates.
#
# Run this once, on a machine you trust, to turn on update *authenticity*.
#
# Until you do, NoDoze verifies the SHA-256 digest GitHub publishes for the release
# asset — which proves the bytes were not corrupted or swapped in transit, but not
# that they came from you, because the digest and the payload share an origin.
# A signature made with a key that never leaves your hands is what closes that.
#
# It prints two things:
#   - a PRIVATE key → paste into the repo secret UPDATE_SIGNING_KEY (never commit it)
#   - a PUBLIC key  → paste into UpdateSignature.trustedPublicKeyBase64 and commit
#
# The moment a build ships with a public key compiled in, that build requires a
# valid signature for every future update, and no attacker who controls the release
# feed can talk it out of that — the key is already on the user's disk. Which also
# means: if you lose the private key, shipped clients will refuse every subsequent
# update and users must reinstall by hand. Back it up somewhere you trust.
#
# Usage: ./scripts/generate-signing-key.sh

set -euo pipefail

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

PRIV="${WORK}/private.pem"
openssl genpkey -algorithm ed25519 -out "${PRIV}" 2>/dev/null

# The raw 32-byte public key, base64 — the form CryptoKit's
# Curve25519.Signing.PublicKey(rawRepresentation:) expects. openssl emits DER with a
# 12-byte SPKI header; strip it.
PUB_B64="$(openssl pkey -in "${PRIV}" -pubout -outform DER 2>/dev/null | tail -c 32 | base64)"

echo "═══════════════════════════════════════════════════════════════════════"
echo " 1. PRIVATE KEY — repo secret  UPDATE_SIGNING_KEY"
echo "    gh secret set UPDATE_SIGNING_KEY < the block below"
echo "    Never commit this. Back it up: losing it bricks updates for everyone"
echo "    already running a signature-enforcing build."
echo "═══════════════════════════════════════════════════════════════════════"
cat "${PRIV}"
echo
echo "═══════════════════════════════════════════════════════════════════════"
echo " 2. PUBLIC KEY — commit this into Sources/UpdateSignature.swift as"
echo "    UpdateSignature.trustedPublicKeyBase64"
echo "═══════════════════════════════════════════════════════════════════════"
echo "${PUB_B64}"
echo
echo "Then: tag a release. The workflow signs the asset digest when the secret"
echo "exists, and every client running that build onward enforces the signature."
