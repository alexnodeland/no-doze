// UpdateSignature.swift
// The authenticity decision for an update: is a signature required, and does the
// one we were given satisfy the policy? In coverage. Imports only Foundation.
//
// The digest check in `UpdatePlan` establishes *integrity* — the bytes are the bytes
// the release advertised. It cannot establish *authenticity*, because the digest and
// the payload come from the same origin: whoever can publish a release can publish a
// matching pair. Only a signature made with a key that never leaves the maintainer's
// hands can do that (ADR 0018).
//
// The verification itself (Ed25519) is CryptoKit, in a shim. What lives here is the
// policy — including the one genuinely delicate rule, below.

import Foundation

enum UpdateSignature {

    /// Whether this build enforces signatures, and why.
    enum Requirement: Equatable {
        /// No public key is compiled in, so no signature can be checked. The build
        /// still verifies the digest. This is the pre-activation state.
        case notEnforced
        /// A public key is compiled in; a valid signature is mandatory.
        case required
    }

    enum Verdict: Error, Equatable {
        /// Nothing to check — this build has no public key. Install on digest alone.
        case skipped
        case valid
        case missingSignature
        case malformedSignature
        case malformedPublicKey
        case invalidSignature
    }

    /// The Ed25519 public key this build trusts, base64, or empty for "not yet
    /// activated". Set by the maintainer; the matching private key is a repository
    /// secret used by the release workflow (see `scripts/generate-signing-key.sh`).
    ///
    /// Deliberately a compile-time constant rather than anything fetched: a key the
    /// attacker can also supply proves nothing.
    static let trustedPublicKeyBase64 = "46q5m0SKuaGcsK7GD8TsPThOrM6qGfbKy9kna1VFX9g="

    /// Whether this build enforces signatures at all.
    ///
    /// **This fails open, and that is the intended design — but only in one
    /// direction.** A build with no key installs on digest alone, exactly as v0.4.0
    /// did. A build *with* a key can never be talked out of enforcing, because the
    /// key is compiled into the copy already on disk: an attacker who controls the
    /// release feed cannot reach back and remove it. So enforcement is a property of
    /// the installed version, and every version shipped after activation enforces.
    static func requirement(publicKeyBase64: String = trustedPublicKeyBase64) -> Requirement {
        publicKeyBase64.isEmpty ? .notEnforced : .required
    }

    /// Decide the verdict, given the key this build trusts, the signature the release
    /// offered, and the verifier's answer.
    ///
    /// `isValid` is supplied by the caller because Ed25519 verification is CryptoKit;
    /// everything about *when* it must be consulted and what its absence means is
    /// decided here.
    static func verdict(
        publicKeyBase64: String,
        signatureBase64: String?,
        isValid: (Data, Data) -> Bool
    ) -> Verdict {
        if requirement(publicKeyBase64: publicKeyBase64) == .notEnforced {
            return .skipped
        }
        guard let publicKey = decodeBase64(publicKeyBase64), publicKey.count == 32 else {
            return .malformedPublicKey
        }
        guard let signatureBase64, !signatureBase64.isEmpty else {
            return .missingSignature
        }
        guard let signature = decodeBase64(signatureBase64), signature.count == 64 else {
            return .malformedSignature
        }
        return isValid(signature, publicKey) ? .valid : .invalidSignature
    }

    /// Throwing form: succeeds for both `.valid` and `.skipped`, throws the verdict
    /// otherwise. Lets the shim state the requirement without branching on the
    /// answer — every rule about what each verdict *means* stays here, covered.
    static func require(
        publicKeyBase64: String,
        signatureBase64: String?,
        isValid: (Data, Data) -> Bool
    ) throws {
        let verdict = verdict(publicKeyBase64: publicKeyBase64, signatureBase64: signatureBase64, isValid: isValid)
        guard verdict == .valid || verdict == .skipped else {
            throw verdict
        }
    }

    /// The bytes that get signed: the lowercase hex SHA-256 of the asset, as ASCII.
    ///
    /// Signing the digest rather than the archive keeps the signature a fixed 64
    /// bytes and lets the app verify without holding the whole download in memory.
    /// It is sound only because the digest is itself verified against the bytes on
    /// disk first — signature over a hash nobody checked would prove nothing.
    static func signedMessage(forSHA256Hex hex: String) -> Data {
        Data(hex.lowercased().utf8)
    }

    /// Strict base64: `Data(base64Encoded:)` tolerates some malformed input, and a
    /// key or signature is not a place to be generous.
    private static func decodeBase64(_ value: String) -> Data? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        return Data(base64Encoded: trimmed, options: [])
    }
}
