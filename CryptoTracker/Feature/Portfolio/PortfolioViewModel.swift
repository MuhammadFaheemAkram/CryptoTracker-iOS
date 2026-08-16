//
//  PortfolioViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

enum PortfolioState: Equatable {
    /// No holdings recorded yet.
    case empty
    case loaded(PortfolioValuation)

    var valuation: PortfolioValuation {
        if case .loaded(let valuation) = self { return valuation }
        return .empty
    }
}

/// Drives the Portfolio screen.
///
/// The pipeline the whole project has been building toward: a stream that never stops
/// (prices) joined to state the user owns (holdings), revalued from scratch on either.
///
/// ```text
/// ticker.quotes ── scan ──┐
/// holdings (SwiftData) ───┼── CombineLatest4 ── map ── receive(on:) ── sink ─▶ PortfolioValuation
/// coins ──────────────────┤        │
/// currency ───────────────┘   valuation maths
/// ```
///
/// Neither input knows the other exists. A price tick revalues the portfolio; editing an
/// amount revalues the portfolio; nothing recomputes a total by hand, and the header cannot
/// drift out of step with the rows because both come out of the same value.
@MainActor
@Observable
final class PortfolioViewModel {
    private(set) var state: PortfolioState = .empty
    private(set) var currency: Currency

    /// A failed write, surfaced as a transient alert.
    var actionError: AppError?

    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeHoldings: ObserveHoldingsUseCase
    private let removeHolding: RemoveHoldingUseCase
    private let scheduler: DispatchQueue

    private let currencySubject: CurrentValueSubject<Currency, Never>
    private var cancellables = Set<AnyCancellable>()

    init(
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeHoldings: ObserveHoldingsUseCase,
        removeHolding: RemoveHoldingUseCase,
        currency: Currency = .usd,
        scheduler: DispatchQueue = .main
    ) {
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeHoldings = observeHoldings
        self.removeHolding = removeHolding
        self.currency = currency
        self.currencySubject = CurrentValueSubject(currency)
        self.scheduler = scheduler
        bind()
    }

    // MARK: - Intents

    func remove(id: UUID) {
        do {
            try removeHolding.execute(id: id)
        } catch {
            actionError = error as? AppError ?? .unknown(String(describing: error))
        }
    }

    func remove(atOffsets offsets: IndexSet) {
        let positions = state.valuation.positions
        for index in offsets where positions.indices.contains(index) {
            remove(id: positions[index].id)
        }
    }

    func setCurrency(_ currency: Currency) {
        self.currency = currency
        currencySubject.send(currency)
    }

    func dismissError() {
        actionError = nil
    }

    // MARK: - The pipeline

    private func bind() {
        Publishers.CombineLatest4(
            observeCoins.execute(),
            observeQuotes.execute(),
            observeHoldings.execute(),
            currencySubject.removeDuplicates()
        )
        .map { coins, snapshot, holdings, _ -> PortfolioState in
            let valuation = Self.value(coins: coins, snapshot: snapshot, holdings: holdings)
            return valuation.isEmpty ? .empty : .loaded(valuation)
        }
        .receive(on: scheduler)
        .sink { [weak self] state in
            self?.state = state
        }
        .store(in: &cancellables)
    }

    /// Values every holding at the current price.
    ///
    /// Pure and `nonisolated`, like every other derivation in the app: this is the function
    /// the valuation tests exercise directly, with no store, no stream and no clock.
    ///
    /// A holding whose coin is missing from the catalogue, or has no quote yet, is skipped
    /// rather than valued at zero — a portfolio total that silently omits a position is bad,
    /// but one that silently counts it as worthless is worse.
    nonisolated static func value(
        coins: [Coin],
        snapshot: QuoteSnapshot,
        holdings: [Holding]
    ) -> PortfolioValuation {
        guard !holdings.isEmpty else { return .empty }

        let catalogue = Dictionary(uniqueKeysWithValues: coins.map { ($0.id, $0) })

        let positions = holdings.compactMap { holding -> PortfolioPosition? in
            guard
                let coin = catalogue[holding.coinID],
                let quote = snapshot.quotes[holding.coinID]
            else { return nil }

            return PortfolioPosition(
                id: holding.id,
                coin: coin,
                amount: holding.amount,
                buyPrice: holding.buyPrice,
                currentPrice: quote.price,
                change24hPct: quote.change24hPct,
                direction: snapshot.direction(for: holding.coinID)
            )
        }

        return PortfolioValuation(positions: positions)
    }
}
