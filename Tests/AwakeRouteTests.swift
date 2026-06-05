import XCTest

@testable import NoDozeCore

final class AwakeRouteTests: XCTestCase {

    private func route(_ string: String) -> AwakeRoute? {
        AwakeRoute.parse(URL(string: string)!)
    }

    func testStartWithMinutes() {
        XCTAssertEqual(route("nodoze://start?minutes=30"), .start(minutes: 30))
        XCTAssertEqual(route("nodoze://start?minutes=30")?.effect, .activateTimed(seconds: 1800))
    }

    func testStartWithoutMinutesIsIndefinite() {
        XCTAssertEqual(route("nodoze://start"), .startIndefinite)
        XCTAssertEqual(route("nodoze://start")?.effect, .activateIndefinite)
    }

    func testStop() {
        XCTAssertEqual(route("nodoze://stop"), .stop)
        XCTAssertEqual(route("nodoze://stop")?.effect, .stop)
    }

    func testToggle() {
        XCTAssertEqual(route("nodoze://toggle"), .toggle)
        XCTAssertEqual(route("nodoze://toggle")?.effect, .toggle)
    }

    func testExtend() {
        XCTAssertEqual(route("nodoze://extend?minutes=15"), .extend(minutes: 15))
        XCTAssertEqual(route("nodoze://extend?minutes=15")?.effect, .extend(seconds: 900))
    }

    func testNegativeZeroAndInvalidMinutesAreNoOps() {
        XCTAssertEqual(route("nodoze://start?minutes=-5")?.effect, RouteEffect.none)
        XCTAssertEqual(route("nodoze://start?minutes=0")?.effect, RouteEffect.none)
        XCTAssertEqual(route("nodoze://start?minutes=abc")?.effect, RouteEffect.none)
        XCTAssertEqual(route("nodoze://start?minutes=99999999999999999999")?.effect, RouteEffect.none)
        XCTAssertEqual(route("nodoze://extend")?.effect, RouteEffect.none)
    }

    func testForeignSchemesAreIgnored() {
        XCTAssertNil(route("https://start"))
        XCTAssertNil(route("caffeine://start"))
    }

    func testUnknownCommandsAreIgnored() {
        XCTAssertNil(route("nodoze://frobnicate"))
        XCTAssertNil(route("nodoze://"))
    }
}
