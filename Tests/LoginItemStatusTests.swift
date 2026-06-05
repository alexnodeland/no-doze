import XCTest

@testable import NoDozeCore

final class LoginItemStatusTests: XCTestCase {

    func testResolveEnabled() {
        let status = LoginItemStatus.resolve(.enabled)
        XCTAssertTrue(status.isEnabled)
        XCTAssertFalse(status.needsApproval)
        XCTAssertFalse(status.notFound)
    }

    func testResolveNotRegistered() {
        let status = LoginItemStatus.resolve(.notRegistered)
        XCTAssertEqual(status, LoginItemStatus(isEnabled: false, needsApproval: false, notFound: false))
    }

    func testResolveRequiresApproval() {
        XCTAssertTrue(LoginItemStatus.resolve(.requiresApproval).needsApproval)
    }

    func testResolveNotFound() {
        XCTAssertTrue(LoginItemStatus.resolve(.notFound).notFound)
    }

    func testEnableRegistersAndReflectsEnabled() {
        let item = FakeLoginItem(rawStatus: .notRegistered)
        let status = LoginItemCoordinator.apply(enabled: true, to: item)
        XCTAssertEqual(item.registerCount, 1)
        XCTAssertTrue(status.isEnabled)
    }

    func testDisableUnregisters() {
        let item = FakeLoginItem(rawStatus: .enabled)
        let status = LoginItemCoordinator.apply(enabled: false, to: item)
        XCTAssertEqual(item.unregisterCount, 1)
        XCTAssertFalse(status.isEnabled)
    }

    func testEnableThatThrowsRevertsToReality() {
        let item = FakeLoginItem(rawStatus: .notRegistered)
        item.registerError = FakeError()
        let status = LoginItemCoordinator.apply(enabled: true, to: item)
        XCTAssertFalse(status.isEnabled)
    }

    func testDisableThatThrowsRevertsToReality() {
        let item = FakeLoginItem(rawStatus: .enabled)
        item.unregisterError = FakeError()
        let status = LoginItemCoordinator.apply(enabled: false, to: item)
        XCTAssertTrue(status.isEnabled)
    }
}
