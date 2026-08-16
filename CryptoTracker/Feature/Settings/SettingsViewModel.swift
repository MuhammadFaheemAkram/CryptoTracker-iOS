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

    private let observeSettings: ObserveSettingsUseCase
    private let updateCurrency: UpdateCurrencyUseCase
    private let updateInterval: UpdateIntervalUseCase
    private let updateTheme: UpdateThemeUseCase

    private var cancellables = Set<AnyCancellable>()

    init(
        observeSettings: ObserveSettingsUseCase,
        updateCurrency: UpdateCurrencyUseCase,
        updateInterval: UpdateIntervalUseCase,
        updateTheme: UpdateThemeUseCase
    ) {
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
    }

    // MARK: - About

    var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
