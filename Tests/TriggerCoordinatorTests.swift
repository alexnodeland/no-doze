import XCTest

@testable import NoDozeCore

final class TriggerCoordinatorTests: XCTestCase {

    func testDemandFromIdleActivates() {
        let coordinator = TriggerCoordinator()
        XCTAssertEqual(coordinator.demandChanged(demand: true, isActive: false), .activate)
        XCTAssertTrue(coordinator.triggerHeld)
    }

    func testDemandWhileAlreadyActiveDoesNothing() {
        let coordinator = TriggerCoordinator()
        XCTAssertEqual(coordinator.demandChanged(demand: true, isActive: true), .none)
        XCTAssertFalse(coordinator.triggerHeld)
    }

    func testDemandDropDeactivatesTriggerHeldSession() {
        let coordinator = TriggerCoordinator()
        _ = coordinator.demandChanged(demand: true, isActive: false)  // triggerHeld = true
        XCTAssertEqual(coordinator.demandChanged(demand: false, isActive: true), .deactivate)
        XCTAssertFalse(coordinator.triggerHeld)
    }

    func testDemandDropWithoutTriggerHeldDoesNothing() {
        let coordinator = TriggerCoordinator()
        XCTAssertEqual(coordinator.demandChanged(demand: false, isActive: true), .none)
    }

    func testManualActivatedClearsTriggerState() {
        let coordinator = TriggerCoordinator()
        _ = coordinator.demandChanged(demand: true, isActive: false)
        coordinator.manualActivated()
        XCTAssertFalse(coordinator.triggerHeld)
        XCTAssertFalse(coordinator.suppressed)
    }

    func testManualStopSuppressesWhileTriggerStillDemands() {
        let coordinator = TriggerCoordinator()
        coordinator.manualDeactivated(demand: true)
        XCTAssertTrue(coordinator.suppressed)
    }

    func testManualStopWithoutDemandDoesNotSuppress() {
        let coordinator = TriggerCoordinator()
        coordinator.manualDeactivated(demand: false)
        XCTAssertFalse(coordinator.suppressed)
    }

    func testSuppressionLifecycle() {
        let coordinator = TriggerCoordinator()
        // Trigger activates.
        XCTAssertEqual(coordinator.demandChanged(demand: true, isActive: false), .activate)
        // User manually stops while the app is still running (demand still true).
        coordinator.manualDeactivated(demand: true)
        XCTAssertTrue(coordinator.suppressed)
        // The still-true demand must NOT re-activate.
        XCTAssertEqual(coordinator.demandChanged(demand: true, isActive: false), .none)
        // The app quits → demand clears → suppression lifts.
        XCTAssertEqual(coordinator.demandChanged(demand: false, isActive: false), .none)
        XCTAssertFalse(coordinator.suppressed)
        // Re-launching the app re-activates.
        XCTAssertEqual(coordinator.demandChanged(demand: true, isActive: false), .activate)
    }
}
