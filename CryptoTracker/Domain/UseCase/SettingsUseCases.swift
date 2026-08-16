//
//  SettingsUseCases.swift
//  CryptoTracker
//
//  Created by BitFuse on 17/08/2026.
//

import Combine
import Foundation

/// Streams the user's preferences.
///
/// Subscribed by every screen that formats money, by the composition root for the tick
/// interval, and by the root view for appearance. Five subscribers, one source.
@MainActor
struct ObserveSettingsUseCase {
    private let repository: SettingsRepository

    init(repository: SettingsRepository) {
        self.repository = repository
    }

    func execute() -> AnyPublisher<AppSettings, Never> {
        repository.settings
    }

    /// Just the currency, de-duplicated — what the pricing pipelines actually want.
    func currency() -> AnyPublisher<Currency, Never> {
        repository.settings
            .map(\.currency)
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    var current: AppSettings { repository.current }
}

/// Changes the fiat currency. Every displayed price reformats without a reload.
@MainActor
struct UpdateCurrencyUseCase {
    private let repository: SettingsRepository

    init(repository: SettingsRepository) {
        self.repository = repository
    }

    func execute(_ currency: Currency) {
        repository.setCurrency(currency)
    }
}

/// Changes how often the market moves, including stopping it.
@MainActor
struct UpdateIntervalUseCase {
    private let repository: SettingsRepository

    init(repository: SettingsRepository) {
        self.repository = repository
    }

    func execute(_ interval: TickInterval) {
        repository.setTickInterval(interval)
    }
}

/// Overrides the system light/dark setting, or stops overriding it.
@MainActor
struct UpdateThemeUseCase {
    private let repository: SettingsRepository

    init(repository: SettingsRepository) {
        self.repository = repository
    }

    func execute(_ appearance: AppearanceMode) {
        repository.setAppearance(appearance)
    }
}
