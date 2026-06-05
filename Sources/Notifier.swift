// Notifier.swift
// IO-SHIM (excluded from the coverage gate): end-of-session and auto-off
// notifications via UNUserNotificationCenter, keyed by epoch so they cancel cleanly.

import Foundation
import UserNotifications

final class Notifier: Notifying {
    private let center = UNUserNotificationCenter.current()

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func scheduleEnd(after seconds: Int, epoch: UInt64) {
        let content = UNMutableNotificationContent()
        content.title = "NoDoze"
        content.body = "Your keep-awake session has ended."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(max(1, seconds)), repeats: false)
        center.add(UNNotificationRequest(identifier: identifier(epoch), content: content, trigger: trigger))
    }

    func cancelEnd(epoch: UInt64) {
        center.removePendingNotificationRequests(withIdentifiers: [identifier(epoch)])
    }

    func notifyAutoOff() {
        let content = UNMutableNotificationContent()
        content.title = "NoDoze"
        content.body = "Turned off — your battery is low."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "nodoze.autooff", content: content, trigger: nil))
    }

    func notifyUpdateAvailable(version: String) {
        let content = UNMutableNotificationContent()
        content.title = "NoDoze update available"
        content.body = "Version \(version) is ready — open Settings to install."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "nodoze.update", content: content, trigger: nil))
    }

    private func identifier(_ epoch: UInt64) -> String {
        "nodoze.end.\(epoch)"
    }
}
