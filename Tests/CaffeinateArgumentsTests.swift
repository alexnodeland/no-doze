import XCTest

@testable import NoDozeCore

final class CaffeinateArgumentsTests: XCTestCase {

    func testDefaultTimedArgvScreenOn() {
        let argv = caffeinateArguments(flags: .fullyAwake, seconds: 1800, pid: 4242)
        XCTAssertEqual(argv, ["-d", "-i", "-t", "1800", "-w", "4242"])
    }

    func testAllowDisplaySleepDropsDashD() {
        let argv = caffeinateArguments(flags: .allowDisplaySleep, seconds: 600, pid: 4242)
        XCTAssertEqual(argv, ["-i", "-t", "600", "-w", "4242"])
    }

    func testClamshellACAddsDashS() {
        let flags = AssertionFlags(preventDisplaySleep: true, clamshellAC: true)
        let argv = caffeinateArguments(flags: flags, seconds: 60, pid: 7)
        XCTAssertEqual(argv, ["-d", "-i", "-s", "-t", "60", "-w", "7"])
    }

    func testDiskIdleAddsDashM() {
        let flags = AssertionFlags(preventDisplaySleep: true, preventDiskIdle: true, clamshellAC: false)
        let argv = caffeinateArguments(flags: flags, seconds: 60, pid: 7)
        XCTAssertEqual(argv, ["-d", "-i", "-m", "-t", "60", "-w", "7"])
    }

    func testAllAdvancedFlagsOrder() {
        let flags = AssertionFlags(preventDisplaySleep: true, preventDiskIdle: true, clamshellAC: true)
        let argv = caffeinateArguments(flags: flags, seconds: nil, pid: 1)
        XCTAssertEqual(argv, ["-d", "-i", "-m", "-s", "-w", "1"])
    }

    func testIndefiniteOmitsDashT() {
        let argv = caffeinateArguments(flags: .fullyAwake, seconds: nil, pid: 4242)
        XCTAssertEqual(argv, ["-d", "-i", "-w", "4242"])
    }

    func testEveryArgvAlwaysEndsWithDashWAndPID() {
        let argv = caffeinateArguments(flags: .allowDisplaySleep, seconds: nil, pid: 999)
        XCTAssertEqual(argv.suffix(2), ["-w", "999"])
    }

    func testAssertionFlagPresets() {
        XCTAssertEqual(AssertionFlags.fullyAwake, AssertionFlags(preventDisplaySleep: true, clamshellAC: false))
        XCTAssertEqual(AssertionFlags.allowDisplaySleep, AssertionFlags(preventDisplaySleep: false, clamshellAC: false))
    }
}
