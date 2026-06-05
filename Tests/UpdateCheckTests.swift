import XCTest

@testable import NoDozeCore

final class UpdateCheckTests: XCTestCase {

    func testCompareAscending() {
        XCTAssertEqual(UpdateCheck.compareVersions("1.0.0", "1.1.0"), .orderedAscending)
    }

    func testCompareDescending() {
        XCTAssertEqual(UpdateCheck.compareVersions("1.2.0", "1.1.0"), .orderedDescending)
    }

    func testCompareSame() {
        XCTAssertEqual(UpdateCheck.compareVersions("1.2.0", "1.2.0"), .orderedSame)
    }

    func testLeadingVStripped() {
        XCTAssertEqual(UpdateCheck.compareVersions("v1.2.0", "1.2.0"), .orderedSame)
    }

    func testDifferentLengthsPadWithZero() {
        XCTAssertEqual(UpdateCheck.compareVersions("1.2", "1.2.0"), .orderedSame)
        XCTAssertEqual(UpdateCheck.compareVersions("1.2.1", "1.2"), .orderedDescending)
    }

    func testNonNumericComponentCountsAsZero() {
        XCTAssertEqual(UpdateCheck.compareVersions("1.x.0", "1.0.0"), .orderedSame)
    }

    func testPickUpdateAvailableWithDownload() {
        let release = GitHubRelease(tagName: "v1.1.0", htmlURL: "https://h", zipAssetURL: "https://zip")
        let info = UpdateCheck.pickUpdate(current: "1.0.0", release: release)
        XCTAssertTrue(info.isAvailable)
        XCTAssertEqual(info.version, "v1.1.0")
        XCTAssertEqual(info.downloadURL, "https://zip")
    }

    func testPickUpdateNotAvailableWhenEqual() {
        let release = GitHubRelease(tagName: "1.2.0", htmlURL: "https://h", zipAssetURL: "https://zip")
        let info = UpdateCheck.pickUpdate(current: "1.2.0", release: release)
        XCTAssertFalse(info.isAvailable)
        XCTAssertNil(info.downloadURL)
    }

    func testPickUpdateNotAvailableWhenOlder() {
        let release = GitHubRelease(tagName: "1.1.0", htmlURL: "https://h", zipAssetURL: "https://zip")
        XCTAssertFalse(UpdateCheck.pickUpdate(current: "1.2.0", release: release).isAvailable)
    }

    func testPickUpdateNewerButNoZipAsset() {
        let release = GitHubRelease(tagName: "2.0.0", htmlURL: "https://h", zipAssetURL: nil)
        let info = UpdateCheck.pickUpdate(current: "1.0.0", release: release)
        XCTAssertTrue(info.isAvailable)
        XCTAssertNil(info.downloadURL)
    }
}
