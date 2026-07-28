import XCTest

@testable import NoDozeCore

/// The installer replaces the running application and `rm -rf`s the old bundle.
/// These are the checks standing between a release feed and that command.
final class UpdatePlanTests: XCTestCase {

    // MARK: - Download validation

    func testAcceptsAGitHubReleaseAsset() {
        XCTAssertNil(UpdatePlan.validateDownload("https://github.com/alexnodeland/no-doze/releases/download/v1/NoDoze-universal.zip"))
        XCTAssertNil(UpdatePlan.validateDownload("https://objects.githubusercontent.com/some/path/NoDoze-universal.zip"))
    }

    func testRejectsPlainHTTP() {
        XCTAssertEqual(UpdatePlan.validateDownload("http://github.com/a/b.zip"), .insecureScheme)
    }

    func testRejectsAnUnexpectedHost() {
        XCTAssertEqual(UpdatePlan.validateDownload("https://evil.example.com/NoDoze-universal.zip"), .unexpectedHost)
        // A lookalike host must not pass on a suffix match.
        XCTAssertEqual(UpdatePlan.validateDownload("https://github.com.evil.example/a.zip"), .unexpectedHost)
    }

    func testRejectsANonZipPayload() {
        XCTAssertEqual(UpdatePlan.validateDownload("https://github.com/a/installer.dmg"), .notAZipAsset)
    }

    func testRejectsAMalformedOrHostlessURL() {
        XCTAssertEqual(UpdatePlan.validateDownload(""), .malformedURL)
        XCTAssertEqual(UpdatePlan.validateDownload("not a url at all"), .malformedURL)
        XCTAssertEqual(UpdatePlan.validateDownload("file:///tmp/NoDoze.zip"), .malformedURL)
    }

    // MARK: - Shell-safety of interpolated paths

    func testOrdinaryPathsAreSafe() {
        XCTAssertTrue(UpdatePlan.isShellSafePath("/Applications/NoDoze.app"))
        XCTAssertTrue(UpdatePlan.isShellSafePath("/Users/someone/Applications/My Apps/NoDoze.app"))
    }

    func testPathsThatCouldEscapeTheQuotesAreRejected() {
        for path in [
            "/Applications/No\"Doze.app",
            "/Applications/No'Doze.app",
            "/Applications/$(whoami).app",
            "/Applications/`id`.app",
            "/Applications/NoDoze.app; rm -rf /",
            "/Applications/NoDoze.app && echo pwned",
            "/Applications/NoDoze.app | tee /tmp/x",
            "/Applications/NoDoze\\.app",
            "/Applications/NoDoze\n.app",
            "/Applications/No*Doze.app",
            "",
        ] {
            XCTAssertFalse(UpdatePlan.isShellSafePath(path), "should have rejected: \(path)")
        }
    }

    // MARK: - The swap script

    func testSwapScriptWaitsForTheOldProcessThenSwapsAndRelaunches() {
        let script = UpdatePlan.swapScript(
            installedPath: "/Applications/NoDoze.app",
            stagedPath: "/tmp/work/NoDoze.app",
            workDirPath: "/tmp/work",
            pid: 4242
        )
        let unwrapped = try? XCTUnwrap(script)
        guard let text = unwrapped ?? nil else {
            return XCTFail("expected a script")
        }
        XCTAssertTrue(text.contains("while kill -0 4242 2>/dev/null; do sleep 0.2; done"))
        XCTAssertTrue(text.contains("rm -rf \"/Applications/NoDoze.app\""))
        XCTAssertTrue(text.contains("mv \"/tmp/work/NoDoze.app\" \"/Applications/NoDoze.app\""))
        XCTAssertTrue(text.contains("open \"/Applications/NoDoze.app\""))
        XCTAssertTrue(text.contains("rm -rf \"/tmp/work\""))

        // The wait must come before the destructive step, or the swap races the
        // still-running app.
        let waitIndex = text.range(of: "while kill -0")
        let removeIndex = text.range(of: "rm -rf \"/Applications")
        XCTAssertNotNil(waitIndex)
        XCTAssertNotNil(removeIndex)
        if let waitIndex, let removeIndex {
            XCTAssertLessThan(waitIndex.lowerBound, removeIndex.lowerBound)
        }
    }

    func testSwapScriptRefusesAnyUnsafePath() {
        XCTAssertNil(UpdatePlan.swapScript(installedPath: "/a\"b", stagedPath: "/tmp/s", workDirPath: "/tmp", pid: 1))
        XCTAssertNil(UpdatePlan.swapScript(installedPath: "/a", stagedPath: "/tmp/$(id)", workDirPath: "/tmp", pid: 1))
        XCTAssertNil(UpdatePlan.swapScript(installedPath: "/a", stagedPath: "/tmp/s", workDirPath: "/tmp/`id`", pid: 1))
    }
}
