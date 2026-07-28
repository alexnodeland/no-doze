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
        let release = GitHubRelease(tagName: "v1.1.0", zipAssetURL: "https://zip")
        let info = UpdateCheck.pickUpdate(current: "1.0.0", release: release)
        XCTAssertTrue(info.isAvailable)
        XCTAssertEqual(info.version, "v1.1.0")
        XCTAssertEqual(info.downloadURL, "https://zip")
    }

    func testPickUpdateNotAvailableWhenEqual() {
        let release = GitHubRelease(tagName: "1.2.0", zipAssetURL: "https://zip")
        let info = UpdateCheck.pickUpdate(current: "1.2.0", release: release)
        XCTAssertFalse(info.isAvailable)
        XCTAssertNil(info.downloadURL)
    }

    func testPickUpdateNotAvailableWhenOlder() {
        let release = GitHubRelease(tagName: "1.1.0", zipAssetURL: "https://zip")
        XCTAssertFalse(UpdateCheck.pickUpdate(current: "1.2.0", release: release).isAvailable)
    }

    func testPickUpdateNewerButNoZipAsset() {
        let release = GitHubRelease(tagName: "2.0.0", zipAssetURL: nil)
        let info = UpdateCheck.pickUpdate(current: "1.0.0", release: release)
        XCTAssertTrue(info.isAvailable)
        XCTAssertNil(info.downloadURL)
    }

    // MARK: - Post-fetch outcome

    func testOutcomeOffersAnAvailableUpdate() {
        let release = GitHubRelease(tagName: "v1.1.0", zipAssetURL: "https://zip", zipAssetDigest: "sha256:abc")
        let outcome = UpdateCheck.outcome(current: "1.0.0", release: release, autoInstall: false)
        XCTAssertEqual(outcome.availableVersion, "v1.1.0")
        XCTAssertEqual(outcome.downloadURL, "https://zip")
        XCTAssertTrue(outcome.shouldNotify)
        XCTAssertFalse(outcome.shouldInstall)
        XCTAssertEqual(outcome.digest, "sha256:abc", "the digest must reach the installer")
    }

    func testOutcomeInstallsWhenAutoInstallIsOn() {
        let release = GitHubRelease(tagName: "2.0.0", zipAssetURL: "https://zip")
        let outcome = UpdateCheck.outcome(current: "1.0.0", release: release, autoInstall: true)
        XCTAssertTrue(outcome.shouldInstall)
    }

    func testOutcomeIsUpToDateWhenNotNewer() {
        let release = GitHubRelease(tagName: "1.0.0", zipAssetURL: "https://zip")
        XCTAssertEqual(UpdateCheck.outcome(current: "1.0.0", release: release, autoInstall: true), .upToDate)
    }

    /// Newer, but with nothing installable behind it — must read as up to date
    /// rather than offering an install with no URL.
    func testOutcomeIsUpToDateWhenTheReleaseHasNoZipAsset() {
        let release = GitHubRelease(tagName: "9.9.9", zipAssetURL: nil)
        let outcome = UpdateCheck.outcome(current: "1.0.0", release: release, autoInstall: true)
        XCTAssertEqual(outcome, .upToDate)
        XCTAssertFalse(outcome.shouldNotify)
        XCTAssertFalse(outcome.shouldInstall)
    }

    func testOutcomeCarriesTheSignatureAssetToTheInstaller() {
        let release = GitHubRelease(
            tagName: "v2.0.0",
            zipAssetURL: "https://zip",
            zipAssetDigest: "sha256:abc",
            signatureAssetURL: "https://zip.sig"
        )
        let outcome = UpdateCheck.outcome(current: "1.0.0", release: release, autoInstall: false)
        XCTAssertEqual(outcome.signatureURL, "https://zip.sig")
    }

    func testUpToDateCarriesNoSignature() {
        XCTAssertNil(UpdateCheck.Outcome.upToDate.signatureURL)
    }
}
