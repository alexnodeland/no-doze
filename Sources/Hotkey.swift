// Hotkey.swift
// A pure global-hotkey value (keycode + our own modifier set + display string).
// The Carbon registration lives in the excluded HotkeyManager shim, which maps
// these modifiers to Carbon's mask. In coverage. Imports only Foundation.

import Foundation

struct Hotkey: Equatable {
    let keyCode: UInt32
    /// The printable key label (e.g. "D") for display.
    let keyLabel: String
    let modifiers: Modifiers

    struct Modifiers: OptionSet, Equatable {
        let rawValue: UInt32
        static let command = Modifiers(rawValue: 1 << 0)
        static let option = Modifiers(rawValue: 1 << 1)
        static let control = Modifiers(rawValue: 1 << 2)
        static let shift = Modifiers(rawValue: 1 << 3)
    }

    /// Default toggle hotkey: ⌃⌥D (control-option-D). keyCode 2 == kVK_ANSI_D.
    static let `default` = Hotkey(keyCode: 2, keyLabel: "D", modifiers: [.control, .option])

    /// Map this hotkey's modifiers onto a foreign bitmask, given that API's bit for
    /// each modifier. Carbon supplies the constants; the mapping itself is ours, so
    /// it belongs here rather than in the registration shim.
    func mask(command: UInt32, option: UInt32, control: UInt32, shift: UInt32) -> UInt32 {
        var mask: UInt32 = 0
        if modifiers.contains(.command) {
            mask |= command
        }
        if modifiers.contains(.option) {
            mask |= option
        }
        if modifiers.contains(.control) {
            mask |= control
        }
        if modifiers.contains(.shift) {
            mask |= shift
        }
        return mask
    }

    /// A menu-style display string, e.g. "⌃⌥D".
    var displayString: String {
        var result = ""
        if modifiers.contains(.control) {
            result += "\u{2303}"
        }
        if modifiers.contains(.option) {
            result += "\u{2325}"
        }
        if modifiers.contains(.shift) {
            result += "\u{21E7}"
        }
        if modifiers.contains(.command) {
            result += "\u{2318}"
        }
        return result + keyLabel
    }
}
