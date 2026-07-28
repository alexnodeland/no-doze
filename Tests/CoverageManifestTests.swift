// CoverageManifestTests.swift
// The pin that makes the 100% gate mean something (ADR 0006).
//
// The gate only sees files compiled into libNoDozeCore.dylib, and that set comes
// from `logic-manifest.txt`. Two ways it could quietly lie:
//
//   1. A file is dropped from the manifest — the denominator shrinks and the gate
//      still reports a green 100%. (coverage-gate.py's required-files pin catches
//      this too; this test catches it before the report is even produced.)
//   2. A NEW logic file is added and nobody touches the manifest — it is never
//      compiled into the dylib, never measured, and nothing complains.
//
// Case 2 is the one no other check catches, so this test enumerates every file in
// `Sources/` and asserts it is EXACTLY partitioned into "in the manifest" and
// "declared excluded, with a reason". Adding a file to Sources/ without deciding
// which side of the coverage boundary it sits on now fails the suite.

import Foundation
import XCTest

@testable import NoDozeCore

final class CoverageManifestTests: XCTestCase {

    /// The files deliberately outside the coverage boundary, each with the reason
    /// it cannot be a pure logic file. Keep the reasons honest — a shim that grows
    /// a real branch belongs on the other side of this line (see ADR 0012).
    private static let declaredExclusions: [String: String] = [
        "NoDozeApp.swift": "@main composition root; SwiftUI App + AppKit delegate",
        "AppViewModel.swift": "@MainActor SwiftUI bridge; Timer, Bundle, Task",
        "PopoverView.swift": "SwiftUI view body",
        "SettingsView.swift": "SwiftUI view body",
        "MenuBarLabelView.swift": "SwiftUI view body",
        "CaffeinateEngine.swift": "spawns Process(/usr/bin/caffeinate)",
        "SystemServices.swift": "mach_continuous_time, Timer, UserDefaults, ProcessInfo",
        "PowerObserver.swift": "NSWorkspace notifications + IOKit power sources",
        "LoginItem.swift": "SMAppService",
        "Notifier.swift": "UNUserNotificationCenter",
        "ReleaseChecker.swift": "URLSession",
        "SignatureFetcher.swift": "URLSession + CryptoKit Ed25519",
        "UpdateInstaller.swift": "URLSession, Process, NSApp",
        "HotkeyManager.swift": "Carbon RegisterEventHotKey",
        "AppMonitor.swift": "NSWorkspace running-application notifications",
        "DisplayMonitor.swift": "CoreGraphics display reconfiguration callbacks",
    ]

    /// The in-coverage manifest, as this test believes it to be. `test.sh` passes
    /// the real `logic-manifest.txt` contents through the environment; the two must
    /// agree, so editing the manifest without editing this list fails here.
    private static let expectedManifest: Set<String> = [
        "Sources/Ports.swift",
        "Sources/AwakeState.swift",
        "Sources/Duration.swift",
        "Sources/DurationFormatter.swift",
        "Sources/CaffeinateArguments.swift",
        "Sources/AwakeRoute.swift",
        "Sources/LoginItemStatus.swift",
        "Sources/UpdateCheck.swift",
        "Sources/UpdateSchedule.swift",
        "Sources/BatteryPolicy.swift",
        "Sources/Settings.swift",
        "Sources/Hotkey.swift",
        "Sources/TriggerPolicy.swift",
        "Sources/TriggerCoordinator.swift",
        "Sources/TransitionPlanner.swift",
        "Sources/SessionController.swift",
        "Sources/SessionCoordinator.swift",
        "Sources/SessionDisplay.swift",
        "Sources/UpdatePlan.swift",
        "Sources/UpdateSignature.swift",
    ]

    private func environmentValue(_ key: String) throws -> String {
        let value = ProcessInfo.processInfo.environment[key] ?? ""
        try XCTSkipIf(value.isEmpty, "\(key) is unset — run the suite via ./test.sh, which exports it.")
        return value
    }

    /// The manifest `test.sh` actually compiled matches the list pinned here.
    func testManifestMatchesWhatTestScriptCompiled() throws {
        let raw = try environmentValue("NODOZE_LOGIC_MANIFEST")
        let compiled = Set(raw.split(separator: ":").map(String.init))

        XCTAssertEqual(
            compiled,
            Self.expectedManifest,
            """
            logic-manifest.txt and CoverageManifestTests.expectedManifest disagree.
            Only in the manifest: \(compiled.subtracting(Self.expectedManifest).sorted())
            Only in the test:     \(Self.expectedManifest.subtracting(compiled).sorted())
            """
        )
    }

    /// Every file in `Sources/` is either in coverage or explicitly excluded — no
    /// file may sit in neither set and go silently unmeasured.
    func testEverySourceFileIsClassified() throws {
        let projectDir = try environmentValue("NODOZE_PROJECT_DIR")
        let sources = URL(fileURLWithPath: projectDir).appendingPathComponent("Sources")
        let names = try FileManager.default
            .contentsOfDirectory(atPath: sources.path)
            .filter { $0.hasSuffix(".swift") }

        XCTAssertFalse(names.isEmpty, "no Swift files found in \(sources.path)")

        let inCoverage = Set(Self.expectedManifest.map { ($0 as NSString).lastPathComponent })
        let excluded = Set(Self.declaredExclusions.keys)

        let unclassified = Set(names).subtracting(inCoverage).subtracting(excluded)
        XCTAssertTrue(
            unclassified.isEmpty,
            """
            \(unclassified.sorted()) is in Sources/ but is neither in logic-manifest.txt nor
            in declaredExclusions. Decide which side of the coverage boundary it sits on
            (see the rule at the top of logic-manifest.txt) and record it.
            """
        )

        let vanished = inCoverage.union(excluded).subtracting(names)
        XCTAssertTrue(vanished.isEmpty, "\(vanished.sorted()) is classified here but no longer exists in Sources/")
    }

    /// The two classifications are mutually exclusive.
    func testClassificationsDoNotOverlap() {
        let inCoverage = Set(Self.expectedManifest.map { ($0 as NSString).lastPathComponent })
        let overlap = inCoverage.intersection(Self.declaredExclusions.keys)
        XCTAssertTrue(overlap.isEmpty, "\(overlap.sorted()) is both in coverage and declared excluded")
    }

    /// Every exclusion carries a stated reason — the exclusion list is an argument,
    /// not a list of names.
    func testEveryExclusionHasAReason() {
        for (file, reason) in Self.declaredExclusions {
            XCTAssertFalse(reason.isEmpty, "\(file) is excluded without a reason")
        }
    }
}
