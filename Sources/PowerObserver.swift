// PowerObserver.swift
// IO-SHIM (excluded from the coverage gate): bridges NSWorkspace sleep/wake
// notifications and IOKit power-source changes into the SystemPowerObserving port.

import AppKit
import Foundation
import IOKit.ps

final class PowerObserver: SystemPowerObserving {
    var onWillSleep: (() -> Void)?
    var onDidWake: (() -> Void)?
    var onLowPower: ((BatterySnapshot) -> Void)?
    private var runLoopSource: CFRunLoopSource?

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onWillSleep?()
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onDidWake?()
        }

        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let source = IOPSNotificationCreateRunLoopSource(
            { rawContext in
                guard let rawContext else { return }
                let observer = Unmanaged<PowerObserver>.fromOpaque(rawContext).takeUnretainedValue()
                observer.onLowPower?(PowerObserver.snapshot())
            },
            context
        )?.takeRetainedValue()
        if let source {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    /// Read the current battery state. Absent/unknown reads as "no battery".
    static func snapshot() -> BatterySnapshot {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
            let first = list.first,
            let description = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any]
        else {
            return BatterySnapshot(isPresent: false, isCharging: false, percent: 0)
        }
        let capacity = description[kIOPSCurrentCapacityKey] as? Int ?? 0
        let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
        let state = description[kIOPSPowerSourceStateKey] as? String ?? ""
        let onAC = state == kIOPSACPowerValue
        let percent = maximum > 0 ? capacity * 100 / maximum : 0
        return BatterySnapshot(isPresent: true, isCharging: onAC, percent: percent)
    }
}
