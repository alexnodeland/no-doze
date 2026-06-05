// DisplayMonitor.swift
// IO-SHIM (excluded from the coverage gate): reports whether an external (non-
// builtin) display is connected, and notifies on display reconfiguration.

import CoreGraphics
import Foundation

final class DisplayMonitor {
    var onChange: ((Bool) -> Void)?

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback(
            { _, _, userData in
                guard let userData else { return }
                let monitor = Unmanaged<DisplayMonitor>.fromOpaque(userData).takeUnretainedValue()
                monitor.onChange?(DisplayMonitor.hasExternalDisplay())
            },
            context
        )
        onChange?(DisplayMonitor.hasExternalDisplay())
    }

    static func hasExternalDisplay() -> Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return false
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return false
        }
        return displays.contains { CGDisplayIsBuiltin($0) == 0 }
    }
}
