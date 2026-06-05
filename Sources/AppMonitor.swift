// AppMonitor.swift
// IO-SHIM (excluded from the coverage gate): observes NSWorkspace launch/quit and
// reports the set of running bundle identifiers. The decision about whether the
// running set should keep the Mac awake is the pure, covered TriggerPolicy.

import AppKit

final class AppMonitor {
    var onChange: ((Set<String>) -> Void)?

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.emit()
            }
        }
        emit()
    }

    private func emit() {
        onChange?(runningBundleIDs())
    }

    func runningBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
    }
}
