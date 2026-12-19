//
//  WatchlistViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Every state the Watchlist screen can be in.
///
/// `empty` here means "nothing starred yet", not "no search matches" — a different thing
/// from the market's empty state, with different copy and a different next action.
enum WatchlistState: Equatable {
    case empty
    case loaded([CoinRowModel])

    var rows: [CoinRowModel] {
        if case .loaded(let rows) = self { return rows }
        return []
    }
}

/// Drives the Watchlist screen.
///
/// Same shape as the market pipeline over different inputs — and notably **no load**. The
/// catalogue and the price stream are already running for the whole app; this screen just
/// joins them to the stored watchlist:
///
/// ```text
/// coins ─────────┐
/// quotes + scan ─┼─ CombineLatest4 ─ map ─ receive(on:) ─ sink ─▶ WatchlistState
/// watchlist ─────┤
/// currency ──────┘
/// ```
///
/// Rows are ordered by the user's own arrangement, not by rank — that is the whole point
/// of a watchlist.
@MainActor
@Observable
final class WatchlistViewModel {
    private(set) var state: WatchlistState = .empty
    private(set) var currency: DisplayCurrency

    /// A failed write, surfaced as a transient alert.
    var actionError: AppError?

    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeWatchlist: ObserveWatchlistUseCase
    private let observeCurrency: ObserveDisplayCurrencyUseCase
    private let removeFromWatchlist: RemoveFromWatchlistUseCase
    private let reorderWatchlist: ReorderWatchlistUseCase
    private let scheduler: DispatchQueue

    private var cancellables = Set<AnyCancellable>()

    init(
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeWatchlist: ObserveWatchlistUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        removeFromWatchlist: RemoveFromWatchlistUseCase,
        reorderWatchlist: ReorderWatchlistUseCase,
        scheduler: DispatchQueue = .main
    ) {
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeWatchlist = observeWatchlist
        self.observeCurrency = observeCurrency
        self.removeFromWatchlist = removeFromWatchlist
        self.reorderWatchlist = reorderWatchlist
        self.currency = observeCurrency.current
        self.scheduler = scheduler
        bind()
    }

    // MARK: - Intents

    func remove(_ coinID: String) {
        perform { try removeFromWatchlist.execute(coinID) }
    }

    func remove(atOffsets offsets: IndexSet) {
        let ids = offsets.compactMap { state.rows.indices.contains($0) ? state.rows[$0].id : nil }
        for id in ids {
            perform { try removeFromWatchlist.execute(id) }
        }
    }

    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        perform { try reorderWatchlist.execute(fromOffsets: offsets, toOffset: destination) }
    }

    func dismissError() {
        actionError = nil
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            actionError = error as? AppError ?? .unknown(String(describing: error))
        }
    }

    // MARK: - The pipeline

    private func bind() {
        Publishers.CombineLatest4(
            observeCoins.execute(),
            observeQuotes.execute(),
            observeWatchlist.execute(),
            observeCurrency.execute()
        )
        .map { coins, snapshot, watchlist, currency -> (WatchlistState, DisplayCurrency) in
            let rows = Self.buildRows(coins: coins, snapshot: snapshot, watchlist: watchlist)
            let state: WatchlistState = rows.isEmpty
                ? .empty
                : .loaded(MarketViewModel.render(rows, currency: currency))
            return (state, currency)
        }
        .receive(on: scheduler)
        .sink { [weak self] state, currency in
            self?.currency = currency
            self?.state = state
        }
        .store(in: &cancellables)
    }

    /// Joins the catalogue and the live prices down to the starred coins, in the user's
    /// order.
    ///
    /// A starred coin missing from the catalogue is dropped rather than shown blank: it can
    /// only happen if a coin left the seed while its `WatchItem` survived, and a row with a
    /// name and no price would be worse than no row.
    nonisolated static func buildRows(
        coins: [Coin],
        snapshot: QuoteSnapshot,
        watchlist: Watchlist
    ) -> [MarketCoin] {
        guard !watchlist.isEmpty else { return [] }

        let catalogue = Dictionary(uniqueKeysWithValues: coins.map { ($0.id, $0) })

        return watchlist.coinIDs.compactMap { id in
            guard let coin = catalogue[id], let quote = snapshot.quotes[id] else { return nil }
            return MarketCoin(
                coin: coin,
                quote: quote,
                direction: snapshot.direction(for: id),
                isWatched: true
            )
        }
    }
}
