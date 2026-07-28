// UpdatePlan.swift
// The decisions inside the update installer: is this URL something we will
// download, is the staged bundle the shape we expect, and exactly what command
// swaps it in. In coverage. Imports only Foundation.
//
// The installer is the most destructive code in the app — it `rm -rf`s the running
// app bundle and relaunches — and it was entirely on the excluded side of the
// coverage boundary, with its shell command built by string interpolation at the
// point of use. The mechanism (download, unzip, spawn) genuinely cannot be tested
// here. The decisions can, and now are.

import Foundation

enum UpdatePlan {

    enum Rejection: Error, Equatable {
        case malformedURL
        case insecureScheme
        case unexpectedHost
        case notAZipAsset
        case missingDigest
        case unsupportedDigestAlgorithm
        case malformedDigest
        case digestMismatch(expected: String, actual: String)
    }

    /// Parse GitHub's `"sha256:<hex>"` asset digest into the bare lowercase hex.
    ///
    /// Fails closed on anything unexpected. A digest we cannot parse must not be
    /// treated as "no digest, carry on" — that would make the check trivially
    /// bypassable by malforming the field.
    static func expectedSHA256(fromAssetDigest digest: String?) -> Result<String, Rejection> {
        guard let digest, !digest.isEmpty else {
            return .failure(.missingDigest)
        }
        let parts = digest.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return .failure(.malformedDigest)
        }
        guard parts[0].lowercased() == "sha256" else {
            return .failure(.unsupportedDigestAlgorithm)
        }
        let hex = parts[1].lowercased()
        guard hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) else {
            return .failure(.malformedDigest)
        }
        return .success(hex)
    }

    /// Compare a computed hash against the expected one. Case-insensitive, because
    /// the two sides come from different tools.
    static func verifySHA256(expected: String, actual: String) -> Rejection? {
        let lhs = expected.lowercased()
        let rhs = actual.lowercased()
        if lhs == rhs {
            return nil
        }
        return .digestMismatch(expected: lhs, actual: rhs)
    }

    /// Throwing form, so the installer can state the requirement without branching
    /// on it — the decision stays here, where it is covered.
    static func requireMatchingSHA256(expected: String, actual: String) throws {
        if let rejection = verifySHA256(expected: expected, actual: actual) {
            throw rejection
        }
    }

    /// Hosts we will accept an executable payload from. The download replaces the
    /// running application, so this is deliberately a short allowlist rather than
    /// "whatever the release JSON said" — a redirect or a tampered feed should not
    /// be able to point the installer at an arbitrary origin.
    static let allowedHosts: Set<String> = ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com"]

    /// Vet a download URL before anything is fetched.
    static func validateDownload(_ urlString: String) -> Rejection? {
        guard let components = URLComponents(string: urlString), let host = components.host, !host.isEmpty else {
            return .malformedURL
        }
        guard components.scheme == "https" else {
            return .insecureScheme
        }
        guard allowedHosts.contains(host) else {
            return .unexpectedHost
        }
        guard components.path.hasSuffix(".zip") else {
            return .notAZipAsset
        }
        return nil
    }

    /// A path is safe to interpolate into a shell command only if it cannot end the
    /// quoted string it sits in or start a substitution. Bundle paths are normally
    /// tame, but "normally" is not a property the installer should rely on when the
    /// command it builds contains `rm -rf`.
    static func isShellSafePath(_ path: String) -> Bool {
        if path.isEmpty {
            return false
        }
        let forbidden: Set<Character> = ["\"", "'", "`", "$", "\\", "\n", "\r", ";", "&", "|", "<", ">", "*", "?"]
        return !path.contains { forbidden.contains($0) }
    }

    /// The swap script: wait for the old process to exit, replace the bundle, clear
    /// quarantine, relaunch, and clean up. Returned as a value so its shape is
    /// testable rather than being assembled inline at the moment it is run.
    ///
    /// Returns `nil` if any path is not safe to interpolate — the installer must
    /// refuse rather than build a command it cannot vouch for.
    static func swapScript(installedPath: String, stagedPath: String, workDirPath: String, pid: Int32) -> String? {
        guard isShellSafePath(installedPath), isShellSafePath(stagedPath), isShellSafePath(workDirPath) else {
            return nil
        }
        return """
            #!/bin/bash
            set -u
            while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
            rm -rf "\(installedPath)"
            mv "\(stagedPath)" "\(installedPath)"
            xattr -cr "\(installedPath)" 2>/dev/null
            open "\(installedPath)"
            rm -rf "\(workDirPath)"
            """
    }
}
