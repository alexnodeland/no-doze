// UpdateCheck.swift
// Synchronous update-decision logic (the async fetch lives in the excluded
// ReleaseChecker shim). In coverage. Imports only Foundation.

import Foundation

enum UpdateCheck {
    /// The result of comparing the running version against the latest release.
    struct UpdateInfo: Equatable {
        let isAvailable: Bool
        let version: String
        /// The universal `.zip` download URL — only set when an update is available.
        let downloadURL: String?
    }

    /// Compare dotted versions; a single leading `v` is stripped from each.
    /// Non-numeric components count as 0; missing components count as 0.
    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = components(lhs)
        let right = components(rhs)
        let count = max(left.count, right.count)
        var index = 0
        while index < count {
            let lv = index < left.count ? left[index] : 0
            let rv = index < right.count ? right[index] : 0
            if lv < rv {
                return .orderedAscending
            }
            if lv > rv {
                return .orderedDescending
            }
            index += 1
        }
        return .orderedSame
    }

    /// Decide whether `release` is an update over `current`.
    static func pickUpdate(current: String, release: GitHubRelease) -> UpdateInfo {
        let isNewer = compareVersions(current, release.tagName) == .orderedAscending
        return UpdateInfo(
            isAvailable: isNewer,
            version: release.tagName,
            downloadURL: isNewer ? release.zipAssetURL : nil
        )
    }

    /// What the app should do once a release has been fetched.
    struct Outcome: Equatable {
        /// The version to show, when one is available.
        let availableVersion: String?
        /// The zip to download, when one is available *and* the release has an asset.
        let downloadURL: String?
        /// The digest published for that asset, carried to the installer, which
        /// refuses to install without it.
        var digest: String?
        /// The detached signature asset, when the release carries one.
        var signatureURL: String?
        /// Whether to post the "update available" notification.
        let shouldNotify: Bool
        /// Whether to begin installing without asking (the auto-install setting).
        let shouldInstall: Bool

        /// Nothing to do — either up to date, or newer but with no installable asset.
        static let upToDate = Outcome(
            availableVersion: nil,
            downloadURL: nil,
            digest: nil,
            signatureURL: nil,
            shouldNotify: false,
            shouldInstall: false
        )
    }

    /// The full post-fetch decision, including the "newer but no downloadable asset"
    /// case — which must read as up-to-date rather than offering an install with no
    /// URL behind it.
    static func outcome(current: String, release: GitHubRelease, autoInstall: Bool) -> Outcome {
        let info = pickUpdate(current: current, release: release)
        guard info.isAvailable, let url = info.downloadURL else {
            return .upToDate
        }
        return Outcome(
            availableVersion: info.version,
            downloadURL: url,
            digest: release.zipAssetDigest,
            signatureURL: release.signatureAssetURL,
            shouldNotify: true,
            shouldInstall: autoInstall
        )
    }

    private static func components(_ version: String) -> [Int] {
        let trimmed = version.hasPrefix("v") ? String(version.dropFirst()) : version
        return trimmed.split(separator: ".").map { Int($0) ?? 0 }
    }
}
