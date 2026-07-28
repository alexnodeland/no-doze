// UpdateInstaller.swift
// IO-SHIM (excluded from the coverage gate): downloads the update zip, unpacks it,
// strips the quarantine flag (the app is unsandboxed, so it may), and hands off to
// a detached helper that waits for this process to quit, swaps the app bundle, and
// relaunches. See ADR 0018 for why this is the honest level of auto-install for an
// ad-hoc-signed app.
//
// Every *decision* here — whether the URL is one we will fetch, whether the paths
// are safe to put in a shell command, and what that command is — lives in the pure,
// covered `UpdatePlan`. This file is download, unzip, spawn.

import AppKit
import CryptoKit
import Foundation

final class UpdateInstaller: UpdateInstalling {
    enum InstallError: Error, Equatable {
        case rejectedURL(UpdatePlan.Rejection)
        case noAppInArchive
        case unsafePaths
        case signatureRejected(UpdateSignature.Verdict)
    }

    func downloadAndInstall(from urlString: String, expectedDigest: String?, signatureURL: String?) async throws {
        if let rejection = UpdatePlan.validateDownload(urlString) {
            throw InstallError.rejectedURL(rejection)
        }
        // Fail closed before fetching: an asset we cannot pin a hash to is not
        // installed at all, rather than installed unverified.
        let expectedHash = try UpdatePlan.expectedSHA256(fromAssetDigest: expectedDigest).get()
        guard let url = URL(string: urlString) else {
            throw InstallError.rejectedURL(.malformedURL)
        }
        let (downloaded, _) = try await URLSession.shared.download(from: url)

        let actualHash = try Self.sha256Hex(ofFileAt: downloaded)
        try UpdatePlan.requireMatchingSHA256(expected: expectedHash, actual: actualHash)
        // Authenticity. Every rule — whether a signature is required at all, and what
        // each failure means — is the covered UpdateSignature; this only fetches the
        // detached signature and lends CryptoKit's verifier.
        let message = UpdateSignature.signedMessage(forSHA256Hex: actualHash)
        try UpdateSignature.require(
            publicKeyBase64: UpdateSignature.trustedPublicKeyBase64,
            signatureBase64: await SignatureFetcher.fetch(from: signatureURL),
            isValid: { SignatureFetcher.isValidEd25519(signature: $0, publicKey: $1, message: message) }
        )

        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory.appendingPathComponent("nodoze-update-\(UUID().uuidString)")
        try fileManager.createDirectory(at: workDir, withIntermediateDirectories: true)
        let zipPath = workDir.appendingPathComponent("update.zip")
        try fileManager.moveItem(at: downloaded, to: zipPath)

        // Unpack with ditto (preserves the bundle structure and extended attributes).
        try runProcess("/usr/bin/ditto", ["-x", "-k", zipPath.path, workDir.path])

        let staged = workDir.appendingPathComponent("NoDoze.app")
        guard fileManager.fileExists(atPath: staged.path) else {
            throw InstallError.noAppInArchive
        }
        try? runProcess("/usr/bin/xattr", ["-cr", staged.path])

        guard
            let script = UpdatePlan.swapScript(
                installedPath: Bundle.main.bundleURL.path,
                stagedPath: staged.path,
                workDirPath: workDir.path,
                pid: ProcessInfo.processInfo.processIdentifier
            )
        else {
            throw InstallError.unsafePaths
        }
        let scriptPath = workDir.appendingPathComponent("install.sh")
        try script.write(to: scriptPath, atomically: true, encoding: .utf8)

        let installer = Process()
        installer.executableURL = URL(fileURLWithPath: "/bin/bash")
        installer.arguments = [scriptPath.path]
        try installer.run()  // detached; survives our termination

        await MainActor.run { NSApp.terminate(nil) }
    }

    /// Hash the download incrementally — an app bundle zip should not have to be
    /// resident in memory to be checked.
    private static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func runProcess(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
    }
}
