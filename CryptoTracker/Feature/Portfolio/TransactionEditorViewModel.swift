//
//  TransactionEditorViewModel.swift
//  CryptoTracker
//
//  Phase 7A: record a buy, a sale or a transfer (replaces the holding editor).
//

import Combine
import Foundation

/// Drives the transaction editor sheet.
///
/// The form is plain text (`TransactionForm`) until Save, and every rule lives in `TransactionValidator`, so
/// this class only connects the two: what's typed, the live price to copy, the ledger for the FIFO check.
@MainActor
@Observable
final class TransactionEditorViewModel {

    enum Mode: Equatable {
        case add(coinID: String?, type: TransactionType)
        case edit(Transaction)

        var isEditing: Bool {
            if case .edit = self { return true }
            return false
        }
    }

    let mode: Mode
    var form: TransactionForm {
        // A refused save is about the numbers as they were: changing one clears it.
        didSet { if form != oldValue { saveError = nil } }
    }
    private(set) var coins: [Coin] = []
    /// The person tried to save: blank required fields now show their message.
    private(set) var touched = false
    /// Set when a save fails; shown under the form rather than in an alert, because the
    /// user is mid-task and an alert would take the keyboard away.
    private(set) var saveError: AppError?

    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeTransactions: ObserveTransactionsUseCase
    private let observeCurrency: ObserveDisplayCurrencyUseCase
    private let saveTransaction: SaveTransactionUseCase
    private let locale: Locale
    private let now: () -> Date

    private var latestQuotes: [String: Quote] = [:]
    private var rates: ExchangeRates
    private var cancellables = Set<AnyCancellable>()

    init(
        mode: Mode,
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeTransactions: ObserveTransactionsUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        saveTransaction: SaveTransactionUseCase,
        locale: Locale = .autoupdatingCurrent,
        now: @escaping () -> Date = Date.init
    ) {
        self.mode = mode
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeTransactions = observeTransactions
        self.observeCurrency = observeCurrency
        self.saveTransaction = saveTransaction
        self.locale = locale
        self.now = now
        self.rates = observeCurrency.currentRates

        switch mode {
        case .add(let coinID, let type):
            // New transactions start in the currency the person views the app in, when its rate is known.
            form = TransactionForm(coinID: coinID, type: type, currency: observeCurrency.current.currency, executedAt: now())
        case .edit(let transaction):
            form = TransactionForm(
                coinID: transaction.coinID,
                type: transaction.type,
                amount: DecimalInput.text(for: transaction.amount, maxFractionDigits: 18, locale: locale),
                price: DecimalInput.text(for: transaction.price, maxFractionDigits: 18, locale: locale),
                fee: transaction.fee == 0 ? "" : DecimalInput.text(for: transaction.fee, maxFractionDigits: 18, locale: locale),
                currency: transaction.currency,
                executedAt: transaction.executedAt,
                note: transaction.note ?? ""
            )
        }
        bind()
    }

    // MARK: - Derived

    var title: String {
        switch mode {
        case .add(_, let type): "Add \(type.title.lowercased())"
        case .edit(let transaction): "Edit \(transaction.type.title.lowercased())"
        }
    }

    var selectedCoin: Coin? {
        guard let coinID = form.coinID else { return nil }
        return coins.first { $0.id == coinID }
    }

    var validation: TransactionValidation {
        TransactionValidator.validate(
            form,
            touched: touched,
            now: now(),
            ledger: observeTransactions.current,
            editingID: editingID,
            locale: locale
        )
    }

    /// The currencies a transaction can be entered in: the ones with a known rate (USD always), plus the one
    /// it already has.
    var currencies: [Currency] {
        var known = rates.knownCurrencies
        if !known.contains(form.currency) { known.append(form.currency) }
        return Currency.allCases.filter { known.contains($0) }
    }

    /// The selected coin's live price in the form's currency, offered as a shortcut.
    var currentPrice: Decimal? {
        guard let coinID = form.coinID, let usd = latestQuotes[coinID]?.price,
              let rate = rates.latest(form.currency) else { return nil }
        return usd * rate
    }

    var currentPriceText: String? {
        currentPrice.map { MoneyFormatter.price($0, code: form.currency.code, locale: locale) }
    }

    /// How many of the coin the person holds now (before this transaction), for the Sell form.
    var heldNow: Decimal? {
        guard let coinID = form.coinID else { return nil }
        let ledger = observeTransactions.current.filter { $0.coinID == coinID && $0.id != editingID }
        let entries = PortfolioCalculator.entries(ledger, rates: .empty, currency: .usd).entries
        return (try? Ledger.replay(entries))?.first?.amount ?? 0
    }

    /// price × amount ± fee, as typed: what the person paid or received.
    var totalText: String? {
        guard let amount = DecimalInput.parse(form.amount, locale: locale), amount > 0,
              let price = DecimalInput.parse(form.price, locale: locale) else { return nil }
        let fee = DecimalInput.parse(form.fee, locale: locale) ?? 0
        let total = form.type == .sell ? price * amount - fee : price * amount + fee
        return MoneyFormatter.price(total, code: form.currency.code, locale: locale)
    }

    var totalLabel: String {
        form.type == .sell ? "You received" : (form.type == .buy ? "You paid" : "Worth")
    }

    private var editingID: UUID? {
        if case .edit(let transaction) = mode { return transaction.id }
        return nil
    }

    // MARK: - Intents

    func useCurrentPrice() {
        guard let currentPrice else { return }
        form.price = DecimalInput.text(for: currentPrice, maxFractionDigits: 8, locale: locale)
    }

    /// Returns `true` when the sheet should close.
    @discardableResult
    func save() -> Bool {
        touched = true
        let check = validation
        guard check.isValid,
              let coinID = form.coinID,
              let amount = DecimalInput.parse(form.amount, locale: locale),
              let price = DecimalInput.parse(form.price, locale: locale)
        else {
            saveError = .validation(check.firstMessage ?? "Check the details and try again.")
            return false
        }
        let fee = form.fee.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : (DecimalInput.parse(form.fee, locale: locale) ?? 0)
        let note = form.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = PortfolioCalculator.utcDay(form.executedAt)

        // The rate of the transaction's own day, as the phone knows it; the server replaces it once synced.
        var usdRate = rates.on(day, form.currency)
        var rateDay: String? = usdRate == nil ? nil : day
        if case .edit(let existing) = mode, existing.currency == form.currency,
           PortfolioCalculator.utcDay(existing.executedAt) == day {
            // Same currency, same day: keep the server's rate rather than the phone's guess.
            usdRate = existing.usdRate ?? usdRate
            rateDay = existing.rateDay ?? rateDay
        }

        let transaction = Transaction(
            id: editingID ?? UUID(),
            coinID: coinID,
            type: form.type,
            amount: amount,
            price: price,
            fee: fee,
            currency: form.currency,
            executedAt: form.executedAt,
            note: note.isEmpty ? nil : note,
            usdRate: usdRate,
            rateDay: rateDay,
            isPending: true
        )
        do {
            try saveTransaction.execute(transaction)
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

        // The price shown beside the price field is live, so a user who opens the sheet
        // and hesitates is not offered a stale number to copy.
        observeQuotes.execute()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] snapshot in
                self?.latestQuotes = snapshot.quotes
            }
            .store(in: &cancellables)

        observeCurrency.rates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] rates in
                self?.rates = rates
            }
            .store(in: &cancellables)
    }
}
