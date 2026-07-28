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

    // MARK: - Foreign modifier masks (Carbon supplies the bits, we do the mapping)

    private let cmd: UInt32 = 1 << 8
    private let opt: UInt32 = 1 << 11
    private let ctrl: UInt32 = 1 << 12
    private let shift: UInt32 = 1 << 9

    private func mask(_ hotkey: Hotkey) -> UInt32 {
        hotkey.mask(command: cmd, option: opt, control: ctrl, shift: shift)
    }

    func testDefaultHotkeyMapsToControlOptionOnly() {
        XCTAssertEqual(mask(.default), ctrl | opt)
    }

    func testEachModifierContributesItsOwnBit() {
        XCTAssertEqual(mask(Hotkey(keyCode: 0, keyLabel: "A", modifiers: [.command])), cmd)
        XCTAssertEqual(mask(Hotkey(keyCode: 0, keyLabel: "A", modifiers: [.option])), opt)
        XCTAssertEqual(mask(Hotkey(keyCode: 0, keyLabel: "A", modifiers: [.control])), ctrl)
        XCTAssertEqual(mask(Hotkey(keyCode: 0, keyLabel: "A", modifiers: [.shift])), shift)
    }

    func testNoModifiersIsAnEmptyMask() {
        XCTAssertEqual(mask(Hotkey(keyCode: 0, keyLabel: "A", modifiers: [])), 0)
    }

    func testAllModifiersCombine() {
        let all = Hotkey(keyCode: 0, keyLabel: "A", modifiers: [.command, .option, .control, .shift])
        XCTAssertEqual(mask(all), cmd | opt | ctrl | shift)
    }
}
