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
    private let hotkeyManager: HotkeyManager
    private let appMonitor: AppMonitor
    private let displayMonitor: DisplayMonitor

    private let triggers = TriggerCoordinator()
    private var runningApps: Set<String> = []
    private var externalDisplayConnected = false
    private var currentDemand = false
    private var didPerformLaunch = false

    init(
        controller: SessionController,
        settings: Settings,
        loginItem: LoginItemControlling,
        powerObserver: SystemPowerObserving,
        releaseChecker: ReleaseChecking,
        hotkeyManager: HotkeyManager,
        appMonitor: AppMonitor,
        displayMonitor: DisplayMonitor
    ) {
        self.controller = controller
        self.settings = settings
        self.loginItem = loginItem
        self.powerObserver = powerObserver
        self.releaseChecker = releaseChecker
        self.hotkeyManager = hotkeyManager
        self.appMonitor = appMonitor
        self.displayMonitor = displayMonitor
        self.launchAtLogin = LoginItemStatus.resolve(loginItem.rawStatus).isEnabled
        self.appearance = settings.appearance

        controller.onStateChange = { [weak self] state in self?.render(state) }
        controller.onRemaining = { [weak self] seconds in self?.remainingSeconds = seconds }

        powerObserver.onWillSleep = { [weak self] in self?.controller.handle(.willSleep) }
        powerObserver.onDidWake = { [weak self] in self?.controller.handle(.didWake) }
        powerObserver.onLowPower = { [weak self] snapshot in self?.controller.handle(.lowPower(snapshot)) }
        powerObserver.start()
    }

    /// Wire and start everything that should run once the app is up: hotkey,
    /// app/display monitors, restore-last-session, and the auto update check.
    func performLaunchActions() {
        if didPerformLaunch {
            return
        }
        didPerformLaunch = true

        hotkeyManager.onPressed = { [weak self] in self?.toggle() }
        if settings.globalHotkeyEnabled {
            hotkeyManager.register(.default)
        }

        appMonitor.onChange = { [weak self] running in
            self?.runningApps = running
            self?.evaluateTriggers()
        }
        displayMonitor.onChange = { [weak self] connected in
            self?.externalDisplayConnected = connected
            self?.evaluateTriggers()
        }
        appMonitor.start()
        displayMonitor.start()

        if settings.restoreLastSession, let mode = settings.lastSession {
            triggers.manualActivated()
            controller.handle(.activate(mode))
        }
        if settings.autoCheckUpdates {
            checkForUpdates()
        }
    }

    private func evaluateTriggers() {
        let demand = TriggerPolicy.shouldHoldAwake(
            TriggerConditions(
                watchedApps: Set(settings.triggerApps),
                runningApps: runningApps,
                triggerOnExternalDisplay: settings.triggerOnExternalDisplay,
                externalDisplayConnected: externalDisplayConnected
            )
        )
        currentDemand = demand
        switch triggers.demandChanged(demand: demand, isActive: isActive) {
        case .activate: controller.handle(.activate(.indefinite))
        case .deactivate: controller.handle(.deactivate)
        case .none: break
        }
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

    func toggle() {
        let wasActive = isActive
        controller.handle(.toggle)
        if wasActive {
            triggers.manualDeactivated(demand: currentDemand)
        } else {
            recordManualActivation(.indefinite)
        }
    }

    func activateIndefinite() {
        recordManualActivation(.indefinite)
        controller.handle(.activate(.indefinite))
    }

    func activate(_ preset: Preset) {
        remainingSeconds = preset.seconds ?? 0
        recordManualActivation(preset.mode)
        controller.handle(.activate(preset.mode))
    }

    func activateCustom(minutes: Int) {
        guard let seconds = Preset.customMinutes(minutes) else { return }
        remainingSeconds = seconds
        recordManualActivation(.timed(seconds: seconds))
        controller.handle(.activate(.timed(seconds: seconds)))
    }

    func extend(minutes: Int) {
        guard let seconds = Duration.minutesToSeconds(minutes) else { return }
        controller.handle(.extend(seconds: seconds))
    }

    func stop() {
        triggers.manualDeactivated(demand: currentDemand)
        controller.handle(.deactivate)
    }

    func quit() {
        controller.handle(.quit)
        NSApplication.shared.terminate(nil)
    }

    func apply(route effect: RouteEffect) {
        switch effect {
        case .none: break
        case .activateTimed(let seconds):
            recordManualActivation(.timed(seconds: seconds))
            controller.handle(.activate(.timed(seconds: seconds)))
        case .activateIndefinite:
            recordManualActivation(.indefinite)
            controller.handle(.activate(.indefinite))
        case .stop: stop()
        case .toggle: toggle()
        case .extend(let seconds): controller.handle(.extend(seconds: seconds))
        }
    }

    private func recordManualActivation(_ mode: AwakeMode) {
        triggers.manualActivated()
        settings.lastSession = mode
    }

    /// Re-apply the hotkey registration after the setting changes.
    func updateHotkeyRegistration() {
        if settings.globalHotkeyEnabled {
            hotkeyManager.register(.default)
        } else {
            hotkeyManager.unregister()
        }
    }

    var hotkeyDisplay: String { Hotkey.default.displayString }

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
