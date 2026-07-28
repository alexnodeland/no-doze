// AppViewModel.swift
// VIEW bridge (excluded from the coverage gate): a @MainActor ObservableObject that
// mirrors the covered SessionCoordinator into @Published properties for SwiftUI,
// and owns the genuinely impure launch wiring (Timer, Bundle, monitors, async
// update fetch).
//
// It deliberately holds NO ordering or policy decisions. Session intent and the
// manual-vs-trigger interaction live in SessionCoordinator; presentation lives in
// SessionDisplay / MenuBarPresentation; the update decision lives in UpdateCheck —
// all three in coverage. Everything here should be a forward or an assignment.

import AppKit
import Combine
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isTimed = false
    @Published private(set) var remainingSeconds = 0
    @Published private(set) var updateState: UpdatePhase = .idle
    /// Set when a `caffeinate` spawn fails start-confirmation (ADR 0013), so the UI
    /// can say so instead of silently staying idle. Cleared on the next intent.
    @Published private(set) var startFailed = false
    @Published var launchAtLogin = false
    @Published var appearance: Appearance
    @Published var presetMinutes: [Int]

    let settings: Settings
    private let coordinator: SessionCoordinator
    private let loginItem: LoginItemControlling
    private let powerObserver: SystemPowerObserving
    private let releaseChecker: ReleaseChecking
    private let notifier: Notifying
    private let installer: UpdateInstalling
    private let hotkeyManager: HotkeyManager
    private let appMonitor: AppMonitor
    private let displayMonitor: DisplayMonitor

    private var didPerformLaunch = false
    private var updateTimer: Timer?
    /// The digest and detached signature published for the currently-offered
    /// update, carried to the install.
    private var availableDigest: String?
    private var availableSignatureURL: String?

    init(
        coordinator: SessionCoordinator,
        settings: Settings,
        loginItem: LoginItemControlling,
        powerObserver: SystemPowerObserving,
        releaseChecker: ReleaseChecking,
        notifier: Notifying,
        installer: UpdateInstalling,
        hotkeyManager: HotkeyManager,
        appMonitor: AppMonitor,
        displayMonitor: DisplayMonitor
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.loginItem = loginItem
        self.powerObserver = powerObserver
        self.releaseChecker = releaseChecker
        self.notifier = notifier
        self.installer = installer
        self.hotkeyManager = hotkeyManager
        self.appMonitor = appMonitor
        self.displayMonitor = displayMonitor
        self.launchAtLogin = LoginItemStatus.resolve(loginItem.rawStatus).isEnabled
        self.appearance = settings.appearance
        self.presetMinutes = settings.presetMinutes

        coordinator.onStateChange = { [weak self] state in self?.render(state) }
        coordinator.onRemaining = { [weak self] seconds in self?.remainingSeconds = seconds }
        coordinator.onStartFailure = { [weak self] in
            self?.startFailed = true
            self?.remainingSeconds = 0
        }

        powerObserver.onWillSleep = { [weak self] in self?.coordinator.systemWillSleep() }
        powerObserver.onDidWake = { [weak self] in self?.coordinator.systemDidWake() }
        powerObserver.onLowPower = { [weak self] snapshot in self?.coordinator.powerChanged(snapshot) }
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

        appMonitor.onChange = { [weak self] running in self?.coordinator.runningAppsChanged(running) }
        displayMonitor.onChange = { [weak self] connected in self?.coordinator.externalDisplayChanged(connected) }
        appMonitor.start()
        displayMonitor.start()

        coordinator.restoreLastSessionIfEnabled()

        maybeAutoCheckForUpdates()
        updateTimer = Timer.scheduledTimer(withTimeInterval: UpdateSchedule.dailyInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.maybeAutoCheckForUpdates() }
        }
    }

    private func render(_ state: AwakeState) {
        let display = SessionDisplay.from(state)
        isActive = display.isActive
        isTimed = display.isTimed
        if display.clearsRemaining {
            remainingSeconds = 0
        }
    }

    // MARK: - Menu bar presentation

    var menuSymbol: String { MenuBarPresentation.symbolName(isActive: isActive) }
    var menuText: String? {
        MenuBarPresentation.text(isActive: isActive, isTimed: isTimed, remainingSeconds: remainingSeconds)
    }
    var menuAccessibilityLabel: String {
        MenuBarPresentation.accessibilityLabel(isActive: isActive, isTimed: isTimed, remainingSeconds: remainingSeconds)
    }
    var countdownClock: String { DurationFormatter.secondsToClock(remainingSeconds) }

    // MARK: - Intents (all forwarded; the ordering rules live in the coordinator)

    func toggle() {
        clearStartFailure()
        coordinator.toggle()
    }

    func activateIndefinite() {
        clearStartFailure()
        coordinator.activate(.indefinite)
    }

    func activateCustom(minutes: Int) {
        clearStartFailure()
        if let seconds = coordinator.activateMinutes(minutes) {
            remainingSeconds = seconds
        }
    }

    func extend(minutes: Int) {
        coordinator.extend(minutes: minutes)
    }

    /// Called after a settings toggle that changes the caffeinate argv.
    func assertionFlagsChanged() {
        coordinator.assertionFlagsChanged()
    }

    func stop() {
        coordinator.stop()
    }

    func quit() {
        coordinator.quit()
        NSApplication.shared.terminate(nil)
    }

    func apply(route effect: RouteEffect) {
        clearStartFailure()
        coordinator.apply(route: effect)
    }

    private func clearStartFailure() {
        startFailed = false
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

    func setPresetMinutes(_ values: [Int]) {
        settings.presetMinutes = values
        presetMinutes = settings.presetMinutes
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// Run an automatic check only if enabled and a check is due (daily).
    func maybeAutoCheckForUpdates() {
        guard settings.autoCheckUpdates,
            UpdateSchedule.isCheckDue(lastCheck: settings.lastUpdateCheck, now: Date())
        else {
            return
        }
        checkForUpdates(trigger: .automatic)
    }

    /// The Settings button. Always hits the network — see `UpdateCheckTrigger`.
    func checkForUpdates() {
        checkForUpdates(trigger: .user)
    }

    private func checkForUpdates(trigger: UpdateCheckTrigger) {
        updateState = .checking
        let current = currentVersion
        let autoInstall = settings.autoInstallUpdates
        Task { [weak self] in
            guard let self else { return }
            do {
                let release = try await self.releaseChecker.fetchLatest(bypassingCache: trigger.bypassesCache)
                let outcome = UpdateCheck.outcome(current: current, release: release, autoInstall: autoInstall)
                await MainActor.run {
                    // Stamped on completion, not on attempt: a check that never
                    // reached GitHub should not burn the day's slot.
                    self.settings.lastUpdateCheck = Date()
                    self.applyUpdateOutcome(outcome)
                }
            } catch {
                await MainActor.run { self.updateState = .failed("Couldn’t reach GitHub.") }
            }
        }
    }

    private func applyUpdateOutcome(_ outcome: UpdateCheck.Outcome) {
        guard let version = outcome.availableVersion, let url = outcome.downloadURL else {
            updateState = .upToDate
            return
        }
        updateState = .available(version: version, url: url)
        availableDigest = outcome.digest
        availableSignatureURL = outcome.signatureURL
        if outcome.shouldNotify {
            notifier.notifyUpdateAvailable(version: version)
        }
        if outcome.shouldInstall {
            installUpdate(from: url)
        }
    }

    /// Install the currently-available update (no-op if none).
    func installLatestUpdate() {
        if case .available(_, let url) = updateState {
            installUpdate(from: url)
        }
    }

    private func installUpdate(from url: String) {
        updateState = .installing
        let digest = availableDigest
        let signatureURL = availableSignatureURL
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.installer.downloadAndInstall(from: url, expectedDigest: digest, signatureURL: signatureURL)
            } catch {
                await MainActor.run { self.updateState = .failed("Update failed verification or download.") }
            }
        }
    }
}

/// The update UI state (view-only; the decision logic is the covered UpdateCheck/UpdateSchedule).
enum UpdatePhase: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String, url: String)
    case installing
    case failed(String)
}
