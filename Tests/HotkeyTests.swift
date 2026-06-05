import XCTest

@testable import NoDozeCore

final class HotkeyTests: XCTestCase {

    func testDefaultIsControlOptionD() {
        let hotkey = Hotkey.default
        XCTAssertEqual(hotkey.keyCode, 2)
        XCTAssertEqual(hotkey.keyLabel, "D")
        XCTAssertEqual(hotkey.modifiers, [.control, .option])
        XCTAssertEqual(hotkey.displayString, "\u{2303}\u{2325}D")
    }

    func testDisplayStringWithAllModifiers() {
        let hotkey = Hotkey(keyCode: 0, keyLabel: "A", modifiers: [.control, .option, .shift, .command])
        XCTAssertEqual(hotkey.displayString, "\u{2303}\u{2325}\u{21E7}\u{2318}A")
    }

    func testDisplayStringWithNoModifiers() {
        let hotkey = Hotkey(keyCode: 0, keyLabel: "A", modifiers: [])
        XCTAssertEqual(hotkey.displayString, "A")
    }

    func testEquatable() {
        XCTAssertEqual(Hotkey.default, Hotkey(keyCode: 2, keyLabel: "D", modifiers: [.control, .option]))
        XCTAssertNotEqual(Hotkey.default, Hotkey(keyCode: 3, keyLabel: "D", modifiers: [.control, .option]))
    }
}
