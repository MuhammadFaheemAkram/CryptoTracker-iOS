//
//  CurrencyUseCases.swift
//  CryptoTracker
//
//  Phase 7A: amounts in the chosen currency, really converted.
//

import Combine
import Foundation

/// The chosen currency with today's rate, for every screen that shows money.
///
/// Before 7A the screens subscribed to the *setting* (`Currency`) and printed dollars with its symbol. Now they
/// subscribe to this: the setting combined with the exchange rates, so a new day's rate or a newly loaded one
/// re-prices every screen, and a currency with no rate yet shows dollars, saying so (`isFallback`).
@MainActor
struct ObserveDisplayCurrencyUseCase {
    private let settings: SettingsRepository
    private let fx: FxRepository

    init(settings: SettingsRepository, fx: FxRepository) {
        self.settings = settings
        self.fx = fx
    }

    func execute() -> AnyPublisher<DisplayCurrency, Never> {
        settings.settings
            .map(\.currency)
            .removeDuplicates()
            .combineLatest(fx.rates)
            .map { DisplayCurrency.of($0, rates: $1) }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    var current: DisplayCurrency {
        DisplayCurrency.of(settings.current.currency, rates: fx.current)
    }

    /// Every rate, for converting each transaction at its own day's rate.
    func rates() -> AnyPublisher<ExchangeRates, Never> {
        fx.rates
    }

    var currentRates: ExchangeRates { fx.current }
}
