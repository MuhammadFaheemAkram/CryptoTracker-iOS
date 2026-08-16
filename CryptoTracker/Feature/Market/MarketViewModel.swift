//
//  MarketViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Drives the Market screen.
///
/// The rows shown are a *derivation* of four inputs — the loaded coins, their quotes, the
/// search query and the sort order — never a mutable array the screen edits in place. That
/// discipline is why `buildRows` is a pure static function: this phase calls it from a
/// property setter, and Phase 3 hands the identical function to a Combine
/// `CombineLatest4`, deleting the imperative plumbing below without touching the logic.
@MainActor
@Observable
final class MarketViewModel {
    private(set) var state: MarketState = .loading
    private(set) var currency: Currency

    /// Bound to `.searchable`. Assigning re-derives the rows.
    ///
    /// A computed property with a side effect rather than `didSet`, which `@Observable`
    /// does not support on its tracked storage. Phase 3 replaces the body of this setter
    /// with a `send` into a Combine subject — and gains debouncing for free.
    var searchText: String {
        get { storedSearchText }
        set {
            guard newValue != storedSearchText else { return }
            storedSearchText = newValue
            rebuild()
        }
    }

    /// Bound to the sort menu. Assigning re-derives the rows.
    var sortOption: SortOption {
        get { storedSortOption }
        set {
            guard newValue != storedSortOption else { return }
            storedSortOption = newValue
            rebuild()
        }
    }

    private var storedSearchText = ""
    private var storedSortOption: SortOption = .rank

    private var coins: [Coin] = []
    private var quotes: [String: Quote] = [:]
    private var hasLoaded = false

    private let loadMarket: LoadMarketUseCase

    init(loadMarket: LoadMarketUseCase, currency: Currency = .usd) {
        self.loadMarket = loadMarket
        self.currency = currency
    }

    // MARK: - Intents

    func load() async {
        state = .loading
        do {
            let seed = try await loadMarket.execute()
            coins = seed.coins
            quotes = seed.quotes
            hasLoaded = true
            rebuild()
        } catch is CancellationError {
            // The screen went away mid-load. Leaving the state untouched avoids flashing
            // an error for something the user did on purpose.
            return
        } catch {
            hasLoaded = false
            coins = []
            quotes = [:]
            state = .error(error as? AppError ?? .unknown(String(describing: error)))
        }
    }

    // MARK: - Derivation

    private func rebuild() {
        // Search and sort must not overwrite a loading or failed state — there is nothing
        // to derive from yet.
        guard hasLoaded else { return }

        let rows = Self.buildRows(
            coins: coins,
            quotes: quotes,
            query: storedSearchText,
            sort: storedSortOption
        )
        state = rows.isEmpty ? .empty : .loaded(rows)
    }

    /// Joins coins to their quotes, filters by the query, and orders the result.
    ///
    /// Static, pure and `nonisolated`: no `self`, no clock, no I/O, and no main-actor
    /// requirement. That makes it directly testable, and it is what lets Phase 3 call the
    /// identical function from inside a Combine `map` running off the main actor.
    nonisolated static func buildRows(
        coins: [Coin],
        quotes: [String: Quote],
        query: String,
        sort: SortOption
    ) -> [MarketCoin] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let rows = coins.compactMap { coin -> MarketCoin? in
            // A coin without a quote cannot be priced, so it is not a market row.
            guard let quote = quotes[coin.id] else { return nil }
            guard matches(coin, query: trimmed) else { return nil }
            return MarketCoin(coin: coin, quote: quote)
        }

        return sorted(rows, by: sort)
    }

    /// Case- and diacritic-insensitive containment against name and ticker, so "btc",
    /// "BTC" and "bit" all find Bitcoin.
    nonisolated static func matches(_ coin: Coin, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return coin.name.localizedStandardContains(query)
            || coin.symbol.localizedStandardContains(query)
    }

    /// Orders rows for a sort option.
    ///
    /// Every comparison falls back to rank, because `sorted(by:)` is not a stable sort —
    /// without a tiebreak, two coins sharing a price could swap places between renders.
    nonisolated static func sorted(_ rows: [MarketCoin], by option: SortOption) -> [MarketCoin] {
        switch option {
        case .rank:
            rows.sorted { $0.coin.rank < $1.coin.rank }

        case .price:
            rows.sorted {
                $0.quote.price == $1.quote.price
                    ? $0.coin.rank < $1.coin.rank
                    : $0.quote.price > $1.quote.price
            }

        case .change24h:
            rows.sorted {
                $0.quote.change24hPct == $1.quote.change24hPct
                    ? $0.coin.rank < $1.coin.rank
                    : $0.quote.change24hPct > $1.quote.change24hPct
            }

        case .name:
            rows.sorted {
                let order = $0.coin.name.localizedStandardCompare($1.coin.name)
                return order == .orderedSame
                    ? $0.coin.rank < $1.coin.rank
                    : order == .orderedAscending
            }
        }
    }
}
