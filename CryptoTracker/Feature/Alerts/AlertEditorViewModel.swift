//
//  AlertEditorViewModel.swift
//  CryptoTracker
//
//  Phase 7B: "Tell me when Bitcoin goes above €65,000."
//

import Combine
import Foundation
import Observation

@MainActor
@Observable
final class AlertEditorViewModel {
    var coinID: String?
    var kind: AlertKind = .priceAbove
    var priceText = ""
    var percentText = ""
    var currency: Currency
    var repeats = false

    private(set) var coins: [Coin] = []
    /// The person tried to save: blank fields are now worth complaining about.
    private(set) var touched = false
    private(set) var isSaving = false
    /// The server refused, or the phone is offline. Alerts are online only: nothing is queued.
    private(set) var saveError: AppError?

    private let repository: AlertsRepository
    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeCurrency: ObserveDisplayCurrencyUseCase
    private let locale: Locale
    /// Called after the first alert ever is saved: the moment to ask for notification permission (asking at
    /// launch, before the person knows why, is how permission gets refused).
    private let onSaved: () -> Void
    private var latestQuotes: [String: Quote] = [:]
    private var rates: ExchangeRates
    private var cancellables = Set<AnyCancellable>()

    init(
        coinID: String?,
        repository: AlertsRepository,
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        locale: Locale = .autoupdatingCurrent,
        onSaved: @escaping () -> Void = {}
    ) {
        self.coinID = coinID
        self.repository = repository
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeCurrency = observeCurrency
        self.locale = locale
        self.onSaved = onSaved
        self.rates = observeCurrency.currentRates
        // Price lines start in the currency the person views the app in (when its rate is known): "above
        // €65,000" for someone who sees euros everywhere else.
        self.currency = observeCurrency.current.currency
        bind()
    }

    // MARK: - Derived

    var selectedCoin: Coin? {
        guard let coinID else { return nil }
        return coins.first { $0.id == coinID } ?? observeCoins.coin(id: coinID)
    }

    /// The server judges a price in any of its currencies, but the hint needs a rate: the ones the phone knows.
    var currencies: [Currency] {
        var known = rates.knownCurrencies
        if !known.contains(currency) { known.append(currency) }
        return Currency.allCases.filter { known.contains($0) }
    }

    var coinError: String? { touched && coinID == nil ? "Choose a coin" : nil }

    var priceError: String? {
        guard kind.isPrice, touched || !priceText.isEmpty else { return nil }
        return AlertRules.priceError(priceText, locale: locale)
    }

    var percentError: String? {
        guard !kind.isPrice, touched || !percentText.isEmpty else { return nil }
        return AlertRules.percentError(percentText, kind: kind, locale: locale)
    }

    /// "BTC is at €43,205.68 now": so the person sets a line that makes sense, without leaving the sheet.
    var nowText: String? {
        guard let coin = selectedCoin, let quote = latestQuotes[coin.id] else { return nil }
        if kind.isPrice {
            guard let rate = rates.latest(currency) else { return nil }
            let price = MoneyFormatter.price(quote.price * rate, code: currency.code, locale: locale)
            return "\(coin.symbol.uppercased()) is at \(price) now"
        }
        let change = quote.change24hPct.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always()).locale(locale))
        return "\(coin.symbol.uppercased()) is \(change) % in 24 h now"
    }

    /// The current price, in the chosen currency, for the "Use current price" shortcut.
    var currentPrice: Decimal? {
        guard kind.isPrice, let coinID, let usd = latestQuotes[coinID]?.price, let rate = rates.latest(currency) else {
            return nil
        }
        return usd * rate
    }

    var footer: String {
        if kind.isPrice {
            return "Judged in \(currency.code) at today's rate, so a line in euros stays in euros when the dollar moves."
        }
        return "The change over the last 24 hours, as on the market list."
    }

    // MARK: - Intents

    func useCurrentPrice() {
        guard let currentPrice else { return }
        priceText = DecimalInput.text(for: currentPrice, maxFractionDigits: MoneyFormatter.fractionDigits(for: currentPrice), locale: locale)
    }

    /// Returns true when the sheet should close.
    func save() async -> Bool {
        touched = true
        guard !isSaving, let draft = draft() else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            try await repository.create(draft)
            saveError = nil
            onSaved()
            return true
        } catch {
            saveError = error as? AppError ?? .network
            return false
        }
    }

    /// The form as a draft, or nil while something is missing or out of range.
    func draft() -> AlertDraft? {
        guard let coinID else { return nil }
        if kind.isPrice {
            guard AlertRules.priceError(priceText, locale: locale) == nil,
                  let price = DecimalInput.parse(priceText, locale: locale) else { return nil }
            return AlertDraft(coinID: coinID, kind: kind, price: price, currency: currency, repeats: repeats)
        }
        guard AlertRules.percentError(percentText, kind: kind, locale: locale) == nil,
              let percent = AlertRules.parsePercent(percentText, locale: locale) else { return nil }
        return AlertDraft(coinID: coinID, kind: kind, percent: percent, repeats: repeats)
    }

    // MARK: - Streams

    private func bind() {
        observeCoins.execute()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] coins in self?.coins = coins.sorted { $0.rank < $1.rank } }
            .store(in: &cancellables)

        // Live, so a person who hesitates isn't shown a stale "is at … now".
        observeQuotes.execute()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] snapshot in self?.latestQuotes = snapshot.quotes }
            .store(in: &cancellables)

        observeCurrency.rates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] rates in self?.rates = rates }
            .store(in: &cancellables)
    }
}
