// ReleaseChecker.swift
// IO-SHIM (excluded from the coverage gate): the only async port. Fetches the
// latest GitHub release; the *decision* about whether it is an update is the
// synchronous, covered UpdateCheck.pickUpdate (ADR 0009 logic).

import Foundation

final class ReleaseChecker: ReleaseChecking {
    private let endpoint = URL(string: "https://api.github.com/repos/alexnodeland/no-doze/releases/latest")!

    func fetchLatest() async throws -> GitHubRelease {
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: request)
        let dto = try JSONDecoder().decode(ReleaseDTO.self, from: data)
        let zip = dto.assets.first { $0.name.hasSuffix("universal.zip") }?.browserDownloadURL
        return GitHubRelease(tagName: dto.tagName, htmlURL: dto.htmlURL, zipAssetURL: zip)
    }
}

private struct ReleaseDTO: Decodable {
    let tagName: String
    let htmlURL: String
    let assets: [Asset]

    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case assets
    }
}
