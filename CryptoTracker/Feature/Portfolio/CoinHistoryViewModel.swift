//
//  CoinHistoryViewModel.swift
//  CryptoTracker
//
//  Phase 7A: one coin's transactions.
//

import Combine
import Foundation

/// One row of the history.
struct TransactionRow: Identifiable, Equatable {
    let transaction: Transaction
    /// "Bought 0.5 BTC"
    let title: String
    /// "at $40,000.00 · fee $5.00"
    let detail: String
    /// "-$20,005.00" or "+$11,995.00": money out of or into the person's pocket, in the transaction's currency.
    let total: String

    var id: UUID { transaction.id }
}

/// Drives the history screen pushed from a portfolio row: the transactions behind that one number, newest
/// first, each editable and deletable (with the FIFO check, so a purchase a later sale needed can't go).
@MainActor
@Observable
final class CoinHistoryViewModel {
    let coinID: String
    private(set) var coin: Coin?
    private(set) var rows: [TransactionRow] = []
    /// A refused delete, shown as an alert.
    var actionError: AppError?

    private let observeCoins: ObserveCoinsUseCase
    private let observeTransactions: ObserveTransactionsUseCase
    private let observeCurrency: ObserveDisplayCurrencyUseCase
    private let deleteTransaction: DeleteTransactionUseCase
    private let locale: Locale
    private var cancellables = Set<AnyCancellable>()

    init(
        coinID: String,
        observeCoins: ObserveCoinsUseCase,
        observeTransactions: ObserveTransactionsUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        deleteTransaction: DeleteTransactionUseCase,
        locale: Locale = .autoupdatingCurrent
    ) {
        self.coinID = coinID
        self.observeCoins = observeCoins
        self.observeTransactions = observeTransactions
        self.observeCurrency = observeCurrency
        self.deleteTransaction = deleteTransaction
        self.locale = locale
        bind()
    }

    var title: String { coin?.symbol.uppercased() ?? coinID }

    func delete(id: UUID) {
        do {
            try deleteTransaction.execute(id: id)
        } catch {
            actionError = error as? AppError ?? .unknown(String(describing: error))
        }
    }

    func dismissError() {
        actionError = nil
    }

    private func bind() {
        let coinID = self.coinID
        let locale = self.locale
        observeCoins.execute()
            .combineLatest(observeTransactions.execute())
            .map { coins, transactions -> (Coin?, [TransactionRow]) in
                let coin = coins.first { $0.id == coinID }
                let rows = transactions
                    .filter { $0.coinID == coinID }
                    .sorted { $0.executedAt > $1.executedAt }
                    .map { Self.row($0, symbol: coin?.symbol ?? coinID, locale: locale) }
                return (coin, rows)
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] coin, rows in
                self?.coin = coin
                self?.rows = rows
            }
            .store(in: &cancellables)
    }

    /// Pure: the words and numbers of one row.
    nonisolated static func row(_ transaction: Transaction, symbol: String, locale: Locale = .autoupdatingCurrent) -> TransactionRow {
        let code = transaction.currency.code
        var detail = "at " + MoneyFormatter.price(transaction.price, code: code, locale: locale)
        if transaction.fee > 0 {
            detail += " · fee " + MoneyFormatter.price(transaction.fee, code: code, locale: locale)
        }
        let gross = transaction.total
        let signed: Decimal = switch transaction.type {
        case .buy: -(gross + transaction.fee)
        case .sell: gross - transaction.fee
        case .transferIn: gross
        }
        return TransactionRow(
            transaction: transaction,
            title: "\(transaction.type.verb) " + MoneyFormatter.amount(transaction.amount, symbol: symbol, maxFractionDigits: 18, locale: locale),
            detail: detail,
            total: transaction.type == .transferIn
                ? MoneyFormatter.price(gross, code: code, locale: locale)
                : MoneyFormatter.signed(signed, code: code, locale: locale)
        )
    }
}
