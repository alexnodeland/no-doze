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

    private static func components(_ version: String) -> [Int] {
        let trimmed = version.hasPrefix("v") ? String(version.dropFirst()) : version
        return trimmed.split(separator: ".").map { Int($0) ?? 0 }
    }
}
