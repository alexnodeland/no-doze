// AppViewModel.swift
// VIEW bridge (excluded from the coverage gate): a @MainActor ObservableObject
// that adapts the SessionController + ports to SwiftUI, wires the power observer,
// and exposes intent methods. All decisions live in the covered core.

import AppKit
import Combine
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isTimed = false
    @Published private(set) var remainingSeconds = 0
    @Published var latestUpdate: UpdateCheck.UpdateInfo?
    @Published var launchAtLogin = false
    @Published var appearance: Appearance

    let settings: Settings
    private let controller: SessionController
    private let loginItem: LoginItemControlling
    private let powerObserver: SystemPowerObserving
    private let releaseChecker: ReleaseChecking

    init(
        controller: SessionController,
        settings: Settings,
        loginItem: LoginItemControlling,
        powerObserver: SystemPowerObserving,
        releaseChecker: ReleaseChecking
    ) {
        self.controller = controller
        self.settings = settings
        self.loginItem = loginItem
        self.powerObserver = powerObserver
        self.releaseChecker = releaseChecker
        self.launchAtLogin = LoginItemStatus.resolve(loginItem.rawStatus).isEnabled
        self.appearance = settings.appearance

        controller.onStateChange = { [weak self] state in self?.render(state) }
        controller.onRemaining = { [weak self] seconds in self?.remainingSeconds = seconds }

        powerObserver.onWillSleep = { [weak self] in self?.controller.handle(.willSleep) }
        powerObserver.onDidWake = { [weak self] in self?.controller.handle(.didWake) }
        powerObserver.onLowPower = { [weak self] snapshot in self?.controller.handle(.lowPower(snapshot)) }
        powerObserver.start()
    }

    private func render(_ state: AwakeState) {
        switch state {
        case .idle:
            isActive = false
            isTimed = false
            remainingSeconds = 0
        case .awakeIndefinite:
            isActive = true
            isTimed = false
        case .awakeUntil:
            isActive = true
            isTimed = true
        }
    }

    // MARK: - Menu bar presentation

    var menuSymbol: String { isActive ? "cup.and.saucer.fill" : "cup.and.saucer" }
    var menuText: String? {
        guard isActive, isTimed else { return nil }
        return DurationFormatter.coarseRemainingLabel(remainingSeconds)
    }
    var countdownClock: String { DurationFormatter.secondsToClock(remainingSeconds) }

    // MARK: - Intents

    func toggle() { controller.handle(.toggle) }

    func activateIndefinite() { controller.handle(.activate(.indefinite)) }

    func activate(_ preset: Preset) {
        remainingSeconds = preset.seconds ?? 0
        controller.handle(.activate(preset.mode))
    }

    func activateCustom(minutes: Int) {
        guard let seconds = Preset.customMinutes(minutes) else { return }
        remainingSeconds = seconds
        controller.handle(.activate(.timed(seconds: seconds)))
    }

    func extend(minutes: Int) {
        guard let seconds = Duration.minutesToSeconds(minutes) else { return }
        controller.handle(.extend(seconds: seconds))
    }

    func stop() { controller.handle(.deactivate) }

    func quit() {
        controller.handle(.quit)
        NSApplication.shared.terminate(nil)
    }

    func apply(route effect: RouteEffect) {
        switch effect {
        case .none: break
        case .activateTimed(let seconds): controller.handle(.activate(.timed(seconds: seconds)))
        case .activateIndefinite: controller.handle(.activate(.indefinite))
        case .stop: controller.handle(.deactivate)
        case .toggle: controller.handle(.toggle)
        case .extend(let seconds): controller.handle(.extend(seconds: seconds))
        }
    }

    // MARK: - Settings-facing

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLogin = LoginItemCoordinator.apply(enabled: enabled, to: loginItem).isEnabled
    }

    func setAppearance(_ newValue: Appearance) {
        appearance = newValue
        settings.appearance = newValue
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    func checkForUpdates() {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        Task { [weak self] in
            guard let self, let release = try? await self.releaseChecker.fetchLatest() else { return }
            let info = UpdateCheck.pickUpdate(current: current, release: release)
            await MainActor.run { self.latestUpdate = info }
        }
    }
}
