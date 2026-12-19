//
//  PortfolioViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

enum PortfolioState: Equatable {
    /// Nothing recorded yet.
    case empty
    case loaded(PortfolioValuation)

    var valuation: PortfolioValuation {
        if case .loaded(let valuation) = self { return valuation }
        return .empty
    }
}

/// Drives the Portfolio tab (Phase 7A: from the ledger).
///
/// ```text
/// coins ──────────┐
/// quotes ─────────┤
/// transactions ───┼──▶ PortfolioCalculator.valuation ──▶ state
/// currency+rates ─┘
/// ```
///
/// Every input is a stream, so a price tick, a new transaction, a sync's pull or a new day's exchange rate
/// each re-values the whole screen through the same pure function.
@MainActor
@Observable
final class PortfolioViewModel {
    private(set) var state: PortfolioState = .empty
    private(set) var currency: DisplayCurrency

    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeTransactions: ObserveTransactionsUseCase
    private let observeCurrency: ObserveDisplayCurrencyUseCase
    private let scheduler: DispatchQueue

    private var cancellables = Set<AnyCancellable>()

    init(
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeTransactions: ObserveTransactionsUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        scheduler: DispatchQueue = .main
    ) {
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeTransactions = observeTransactions
        self.observeCurrency = observeCurrency
        self.currency = observeCurrency.current
        self.scheduler = scheduler
        bind()
    }

    /// Transactions saved on this phone and not yet on the account (or never, signed out).
    private(set) var pendingCount = 0

    // MARK: - The pipeline

    private func bind() {
        Publishers.CombineLatest4(
            observeCoins.execute(),
            observeQuotes.execute(),
            observeTransactions.execute(),
            observeCurrency.execute().combineLatest(observeCurrency.rates())
        )
        .map { coins, snapshot, transactions, money -> (PortfolioState, DisplayCurrency, Int) in
            let (currency, rates) = money
            let valuation = Self.value(coins: coins, snapshot: snapshot, transactions: transactions, rates: rates, currency: currency)
            return (valuation.isEmpty ? .empty : .loaded(valuation), currency, transactions.filter(\.isPending).count)
        }
        .receive(on: scheduler)
        .sink { [weak self] state, currency, pending in
            self?.currency = currency
            self?.state = state
            self?.pendingCount = pending
        }
        .store(in: &cancellables)
    }

    /// Values the ledger at the current prices.
    ///
    /// Pure and `nonisolated`, like every other derivation in the app: this is the function
    /// the valuation tests exercise directly, with no store, no stream and no clock.
    nonisolated static func value(
        coins: [Coin],
        snapshot: QuoteSnapshot,
        transactions: [Transaction],
        rates: ExchangeRates = .empty,
        currency: DisplayCurrency = .usd
    ) -> PortfolioValuation {
        PortfolioCalculator.valuation(
            transactions: transactions,
            coins: coins,
            snapshot: snapshot,
            rates: rates,
            currency: currency
        )
    }
}
