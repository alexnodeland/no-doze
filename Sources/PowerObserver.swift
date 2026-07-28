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
    /// The interpretation of the fields — the divide-by-zero guard, the clamp — is
    /// the pure `BatterySnapshot.fromPowerSource`; this only fetches.
    static func snapshot() -> BatterySnapshot {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
            let first = list.first,
            let description = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any]
        else {
            return .absent
        }
        return BatterySnapshot.fromPowerSource(
            capacity: description[kIOPSCurrentCapacityKey] as? Int,
            maximum: description[kIOPSMaxCapacityKey] as? Int,
            powerSourceState: description[kIOPSPowerSourceStateKey] as? String,
            acValue: kIOPSACPowerValue
        )
    }
}
