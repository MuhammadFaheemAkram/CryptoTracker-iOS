//
//  SettingsViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 17/08/2026.
//

import Combine
import Foundation

/// Drives the Settings screen.
///
/// Thinner than the other view models on purpose: it holds no derived state, because
/// settings *are* the state. It reads the store's stream into `@Observable` properties for
/// the pickers to bind to, and writes back through use cases.
///
/// The important part is what it does **not** do. It does not tell the market to reformat,
/// or the ticker to change speed, or the root view to switch appearance. It writes one
/// value; the pipelines that already treat that value as an input do the rest.
@MainActor
@Observable
final class SettingsViewModel {

    /// Bound to the currency picker.
    var currency: Currency {
        get { settings.currency }
        set { updateCurrency.execute(newValue) }
    }

    /// Bound to the interval picker.
    var tickInterval: TickInterval {
        get { settings.tickInterval }
        set { updateInterval.execute(newValue) }
    }

    /// Bound to the appearance picker.
    var appearance: AppearanceMode {
        get { settings.appearance }
        set { updateTheme.execute(newValue) }
    }

    private(set) var settings: AppSettings

    // MARK: Phase 7A: the account

    /// Who is signed in (or was, if the session ended).
    private(set) var session: SessionState
    private(set) var syncStatus: SyncStatus
    /// The currency actually shown (USD while the chosen one's rate is missing).
    private(set) var displayCurrency: DisplayCurrency
    private(set) var isSigningOut = false

    private let observeSettings: ObserveSettingsUseCase
    private let updateCurrency: UpdateCurrencyUseCase
    private let updateInterval: UpdateIntervalUseCase
    private let updateTheme: UpdateThemeUseCase
    private let sync: SyncEngine
    private let auth: AuthRepository

    private var cancellables = Set<AnyCancellable>()

    init(
        observeSettings: ObserveSettingsUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        updateCurrency: UpdateCurrencyUseCase,
        updateInterval: UpdateIntervalUseCase,
        updateTheme: UpdateThemeUseCase,
        session: AuthSession,
        sync: SyncEngine,
        auth: AuthRepository
    ) {
        self.sync = sync
        self.auth = auth
        self.session = session.current
        self.syncStatus = sync.currentStatus
        self.displayCurrency = observeCurrency.current
        self.observeSettings = observeSettings
        self.updateCurrency = updateCurrency
        self.updateInterval = updateInterval
        self.updateTheme = updateTheme
        self.settings = observeSettings.current

        // Reading back from the store rather than trusting the write means the screen shows
        // what was actually persisted — and would still be correct if anything else in the
        // app changed a setting.
        observeSettings.execute()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] settings in
                self?.settings = settings
            }
            .store(in: &cancellables)

        session.state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.session = state }
            .store(in: &cancellables)

        sync.status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in self?.syncStatus = status }
            .store(in: &cancellables)

        observeCurrency.execute()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] currency in self?.displayCurrency = currency }
            .store(in: &cancellables)
    }

    // MARK: - Account intents

    func syncNow() {
        Task { await sync.syncNow() }
    }

    /// What signing out will do. Unsent changes are named, because they are lost: they were
    /// never on the server, and the account's data leaves the phone.
    var signOutWarning: String {
        let base = "Your watchlist and portfolio leave this phone; they stay in your account."
        let pending = syncStatus.pendingChanges
        guard pending > 0 else { return base }
        let changes = pending == 1 ? "1 change hasn't" : "\(pending) changes haven't"
        return "\(changes) reached your account yet and will be lost. " + base
    }

    func signOut() {
        isSigningOut = true
        Task {
            await auth.logout()
            isSigningOut = false
        }
    }

    /// "Synced 2 min ago", "3 changes waiting", or the last problem.
    var syncSummary: String {
        if syncStatus.isSyncing { return "Syncing…" }
        if let problem = syncStatus.problem { return problem }
        var parts: [String] = []
        if let last = syncStatus.lastSyncedAt {
            parts.append("Synced " + last.formatted(.relative(presentation: .named)))
        } else {
            parts.append("Not synced yet")
        }
        if syncStatus.pendingChanges > 0 {
            parts.append("\(syncStatus.pendingChanges) waiting")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - About

    var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
