// ReleaseChecker.swift
// IO-SHIM (excluded from the coverage gate): the only async port. Fetches the
// latest GitHub release; the *decision* about whether it is an update is the
// synchronous, covered UpdateCheck.pickUpdate (ADR 0009 logic).

import Foundation

final class ReleaseChecker: ReleaseChecking {
    private let endpoint = URL(string: "https://api.github.com/repos/alexnodeland/no-doze/releases/latest")!

    func fetchLatest(bypassingCache: Bool) async throws -> GitHubRelease {
        var request = URLRequest(url: endpoint)
        request.cachePolicy = bypassingCache ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: request)
        let dto = try JSONDecoder().decode(ReleaseDTO.self, from: data)
        let asset = dto.assets.first { $0.name.hasSuffix("universal.zip") }
        let signature = dto.assets.first { $0.name.hasSuffix("universal.zip.sig") }
        return GitHubRelease(
            tagName: dto.tagName,
            zipAssetURL: asset?.browserDownloadURL,
            zipAssetDigest: asset?.digest,
            signatureAssetURL: signature?.browserDownloadURL
        )
    }
}

private struct ReleaseDTO: Decodable {
    let tagName: String
    let assets: [Asset]

    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String
        /// GitHub publishes this as `"sha256:<hex>"`. Optional in the API, but the
        /// installer refuses to proceed without it (see UpdatePlan).
        let digest: String?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case digest
        }
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case assets
    }
}
