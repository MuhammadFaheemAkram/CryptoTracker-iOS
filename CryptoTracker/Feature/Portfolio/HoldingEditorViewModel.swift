//
//  HoldingEditorViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Drives the add / edit holding sheet.
///
/// Validation lives here rather than in the view, and *again* in the use case. That is not
/// duplication with a different name: the view model validates so the Save button can be
/// disabled and the reason shown as you type, and the use case validates because it is the
/// boundary — a future CSV import or deep link must not be able to write a negative amount
/// just because it did not go through this form.
@MainActor
@Observable
final class HoldingEditorViewModel {

    enum Mode: Equatable {
        case add(coinID: String?)
        case edit(Holding)

        var isEditing: Bool {
            if case .edit = self { return true }
            return false
        }
    }

    let mode: Mode

    private(set) var coins: [Coin] = []
    private(set) var currency: Currency

    var selectedCoinID: String?
    var amountText: String = ""
    var buyPriceText: String = ""

    /// Set when a save fails; shown under the form rather than in an alert, because the
    /// user is mid-task and an alert would take the keyboard away.
    private(set) var saveError: AppError?

    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeSettings: ObserveSettingsUseCase
    private let addHolding: AddHoldingUseCase
    private let updateHolding: UpdateHoldingUseCase
    private let locale: Locale

    private var latestQuotes: [String: Quote] = [:]
    private var cancellables = Set<AnyCancellable>()

    init(
        mode: Mode,
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeSettings: ObserveSettingsUseCase,
        addHolding: AddHoldingUseCase,
        updateHolding: UpdateHoldingUseCase,
        locale: Locale = .autoupdatingCurrent
    ) {
        self.mode = mode
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeSettings = observeSettings
        self.addHolding = addHolding
        self.updateHolding = updateHolding
        self.currency = observeSettings.current.currency
        self.locale = locale

        switch mode {
        case .add(let coinID):
            selectedCoinID = coinID
        case .edit(let holding):
            selectedCoinID = holding.coinID
            amountText = DecimalInput.text(for: holding.amount, locale: locale)
            buyPriceText = DecimalInput.text(for: holding.buyPrice, locale: locale)
        }

        bind()
    }

    // MARK: - Derived

    var title: String { mode.isEditing ? "Edit holding" : "Add holding" }

    var selectedCoin: Coin? {
        guard let selectedCoinID else { return nil }
        return coins.first { $0.id == selectedCoinID }
    }

    var amount: Decimal? { DecimalInput.parse(amountText, locale: locale) }
    var buyPrice: Decimal? { DecimalInput.parse(buyPriceText, locale: locale) }

    /// The live price of the selected coin, offered as a shortcut for the buy price.
    var currentPrice: Decimal? {
        guard let selectedCoinID else { return nil }
        return latestQuotes[selectedCoinID]?.price
    }

    var currentPriceText: String? {
        guard let currentPrice else { return nil }
        return MoneyFormatter.price(currentPrice, code: currency.code, locale: locale)
    }

    /// What the holding would be worth right now — shown live under the form, so the user
    /// can sanity-check the number they typed before saving it.
    var previewValue: String? {
        guard let amount, amount > 0, let currentPrice else { return nil }
        return MoneyFormatter.price(amount * currentPrice, code: currency.code, locale: locale)
    }

    /// The reason Save is disabled, or `nil` when it is not.
    ///
    /// Only complains about a field once there is something in it: telling someone their
    /// empty form is invalid before they have typed anything is nagging, not help.
    var validationMessage: String? {
        if selectedCoinID == nil { return "Choose a coin." }
        if !amountText.isEmpty && amount == nil { return "Amount doesn't look like a number." }
        if let amount, amount <= 0 { return "Amount must be greater than zero." }
        if !buyPriceText.isEmpty && buyPrice == nil { return "Buy price doesn't look like a number." }
        if let buyPrice, buyPrice < 0 { return "Buy price can't be negative." }
        return nil
    }

    var canSave: Bool {
        selectedCoinID != nil
            && (amount ?? 0) > 0
            && (buyPriceText.isEmpty || (buyPrice ?? -1) >= 0)
    }

    // MARK: - Intents

    func useCurrentPrice() {
        guard let currentPrice else { return }
        buyPriceText = DecimalInput.text(for: currentPrice, maxFractionDigits: 6, locale: locale)
    }

    func select(_ coinID: String) {
        selectedCoinID = coinID
    }

    /// Returns `true` when the sheet should close.
    @discardableResult
    func save() -> Bool {
        guard let coinID = selectedCoinID, let amount, amount > 0 else {
            saveError = .validation(validationMessage ?? "Check the details and try again.")
            return false
        }

        // An empty buy-price field means zero, not invalid — that is an airdrop.
        let price = buyPrice ?? 0

        do {
            switch mode {
            case .add:
                try addHolding.execute(
                    Holding(coinID: coinID, amount: amount, buyPrice: price)
                )
            case .edit(let existing):
                try updateHolding.execute(
                    Holding(
                        id: existing.id,
                        coinID: coinID,
                        amount: amount,
                        buyPrice: price,
                        addedAt: existing.addedAt
                    )
                )
            }
            saveError = nil
            return true
        } catch {
            saveError = error as? AppError ?? .unknown(String(describing: error))
            return false
        }
    }

    // MARK: - Streams

    private func bind() {
        observeCoins.execute()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] coins in
                self?.coins = coins.sorted { $0.rank < $1.rank }
            }
            .store(in: &cancellables)

        // The price shown beside the buy-price field is live, so a user who opens the sheet
        // and hesitates is not offered a stale number to copy.
        observeQuotes.execute()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] snapshot in
                self?.latestQuotes = snapshot.quotes
            }
            .store(in: &cancellables)

        observeSettings.currency()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] currency in
                self?.currency = currency
            }
            .store(in: &cancellables)
    }
}
