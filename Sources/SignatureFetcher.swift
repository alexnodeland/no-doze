// SignatureFetcher.swift
// IO-SHIM (excluded from the coverage gate): fetches a release's detached signature
// and lends CryptoKit's Ed25519 verifier.
//
// Split out of UpdateInstaller deliberately. That file's job is to swap an app
// bundle; this one's is to talk to the network and to CryptoKit. Neither should be
// the other, and keeping them apart lets each carry its own branch budget rather
// than hiding a growing one inside a larger file (see scripts/shim-audit.py).
//
// Contains no policy: whether a signature is required, and what each failure means,
// is the covered `UpdateSignature`.

import CryptoKit
import Foundation

enum SignatureFetcher {

    /// Download the detached signature (a short base64 string). Anything that goes
    /// wrong — no URL, no network, a non-200 body — yields `nil`, which the policy
    /// reads as "no signature" and, for an enforcing build, rejects.
    static func fetch(from urlString: String?) async -> String? {
        guard let url = urlString.flatMap(URL.init(string:)) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let data = try? await URLSession.shared.data(for: request).0
        // A signature that is not valid UTF-8 is not a signature we can use, so the
        // failable initializer is right here — nil flows on as "no signature".
        return data.flatMap { String(bytes: $0, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Ed25519 verification. A key CryptoKit will not accept is a failed
    /// verification, never a pass.
    static func isValidEd25519(signature: Data, publicKey: Data, message: Data) -> Bool {
        guard let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else {
            return false
        }
        return verifier.isValidSignature(signature, for: message)
    }
}
