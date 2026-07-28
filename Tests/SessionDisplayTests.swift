import XCTest

@testable import NoDozeCore

final class SessionDisplayTests: XCTestCase {

    private let deadline = MonoInstant(nanos: 1_800_000_000_000)

    func testIdleIsInactiveAndClearsRemaining() {
        let display = SessionDisplay.from(.idle)
        XCTAssertFalse(display.isActive)
        XCTAssertFalse(display.isTimed)
        XCTAssertTrue(display.clearsRemaining)
    }

    func testIndefiniteIsActiveButNotTimed() {
        let display = SessionDisplay.from(.awakeIndefinite(epoch: 1))
        XCTAssertTrue(display.isActive)
        XCTAssertFalse(display.isTimed)
        XCTAssertFalse(display.clearsRemaining)
    }

    func testTimedIsActiveAndTimed() {
        let state = AwakeState.awakeUntil(deadline: deadline, displayDeadline: Date(timeIntervalSince1970: 0), epoch: 1)
        let display = SessionDisplay.from(state)
        XCTAssertTrue(display.isActive)
        XCTAssertTrue(display.isTimed)
        XCTAssertFalse(display.clearsRemaining)
    }

    // MARK: - Menu bar

    func testSymbolFillsOnlyWhenActive() {
        XCTAssertEqual(MenuBarPresentation.symbolName(isActive: true), "cup.and.saucer.fill")
        XCTAssertEqual(MenuBarPresentation.symbolName(isActive: false), "cup.and.saucer")
    }

    func testMenuTextOnlyForATimedSession() {
        XCTAssertEqual(MenuBarPresentation.text(isActive: true, isTimed: true, remainingSeconds: 541), "9m")
        XCTAssertNil(MenuBarPresentation.text(isActive: true, isTimed: false, remainingSeconds: 541))
        XCTAssertNil(MenuBarPresentation.text(isActive: false, isTimed: false, remainingSeconds: 0))
        XCTAssertNil(MenuBarPresentation.text(isActive: false, isTimed: true, remainingSeconds: 541))
    }

    func testAccessibilityLabelCarriesTheCountdown() {
        XCTAssertEqual(
            MenuBarPresentation.accessibilityLabel(isActive: true, isTimed: true, remainingSeconds: 541),
            "NoDoze: awake, 10 minutes remaining"
        )
        XCTAssertEqual(
            MenuBarPresentation.accessibilityLabel(isActive: true, isTimed: false, remainingSeconds: 0),
            "NoDoze: awake indefinitely"
        )
        XCTAssertEqual(
            MenuBarPresentation.accessibilityLabel(isActive: false, isTimed: false, remainingSeconds: 0),
            "NoDoze: off"
        )
    }
}
