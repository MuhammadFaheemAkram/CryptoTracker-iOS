//
//  MarketViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Drives the Market screen.
///
/// The rows on screen are a **derivation of five inputs** — the loaded coins, the live
/// quote stream, the search query, the sort order and the currency — expressed as one
/// Combine pipeline. Nothing appends to or filters a stored array; when any input changes,
/// the whole list is recomputed from scratch.
///
/// ```text
///  coins ────────────┐
///  quotes + scan ────┼─ CombineLatest3 ─┐
///  watchlist ────────┘                  │
///                                       ├──────────┐
///  searchText ─ debounce ─ dedupe ──────┤          │
///                                       ├─ CombineLatest4 ─ map ─ receive(on:) ─ sink
///  sortOption ─ dedupe ─────────────────┤                    │
///                                       │              derive → render
///  currency ─── dedupe ─────────────────┘                    │
///                                                            ▼
///                                                        MarketState
/// ```
///
/// Phase 2 did the same job with a property setter that called `rebuild()`. That worked
/// for two inputs on a static list; it does not survive a third input arriving on a timer.
/// The whole of that imperative plumbing is gone — the derivation function it called is
/// unchanged.
///
/// Full write-up in `docs/COMBINE_PIPELINES.md`.
@MainActor
@Observable
final class MarketViewModel {
    private(set) var state: MarketState = .loading

    /// Bound to `.searchable`. Feeds the pipeline; the debounce lives there, not here.
    var searchText: String {
        get { searchSubject.value }
        set { searchSubject.send(newValue) }
    }

    /// Bound to the sort menu.
    var sortOption: SortOption {
        get { sortSubject.value }
        set { sortSubject.send(newValue) }
    }

    /// Whatever the user picked in Settings. The pipeline has treated currency as a live
    /// input since Phase 3, so switching from a local subject to the settings store changed
    /// the source and nothing else.
    private(set) var currency: DisplayCurrency = .usd

    /// Phase 7B: Live / Connecting / Reconnecting / Delayed / Paused — drives the chip in the toolbar. Before
    /// 7B the chip only knew "moving or not"; now it says whether the prices can be trusted.
    private(set) var liveStatus: LiveStatus = .off

    /// A failed star, surfaced as a transient alert. `nil` when there is nothing to report.
    var watchError: AppError?

    // MARK: - Pipeline inputs

    private let searchSubject = CurrentValueSubject<String, Never>("")
    private let sortSubject = CurrentValueSubject<SortOption, Never>(.rank)

    // MARK: - Dependencies

    private let loadMarket: LoadMarketUseCase
    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeWatchlist: ObserveWatchlistUseCase
    private let observeCurrency: ObserveDisplayCurrencyUseCase
    private let toggleWatch: ToggleWatchUseCase
    private let repository: MarketRepository
    private let debounceInterval: DispatchQueue.SchedulerTimeType.Stride
    private let scheduler: DispatchQueue

    private var cancellables = Set<AnyCancellable>()
    /// Kept apart from `cancellables`: that set being empty is how `bindIfNeeded` knows it hasn't bound yet.
    private var liveStatusSubscription: AnyCancellable?
    private var hasLoaded = false

    init(
        loadMarket: LoadMarketUseCase,
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeWatchlist: ObserveWatchlistUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        toggleWatch: ToggleWatchUseCase,
        repository: MarketRepository,
        debounceInterval: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(300),
        scheduler: DispatchQueue = .main
    ) {
        self.loadMarket = loadMarket
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeWatchlist = observeWatchlist
        self.observeCurrency = observeCurrency
        self.toggleWatch = toggleWatch
        self.repository = repository
        self.debounceInterval = debounceInterval
        self.scheduler = scheduler
        self.currency = observeCurrency.current
        self.liveStatus = repository.currentLiveStatus

        // From the start, not after the first load: "Connecting" while the list loads is useful too.
        liveStatusSubscription = repository.liveStatus
            .receive(on: scheduler)
            .sink { [weak self] status in self?.liveStatus = status }
    }

    // MARK: - Intents

    func load() async {
        // Only blank the screen when there is nothing to blank. A pull-to-refresh over a
        // live list keeps the list — `.refreshable` already shows its own spinner, and
        // replacing real prices with a skeleton for half a second is a downgrade.
        if !hasLoaded { state = .loading }

        do {
            // The catalogue is published by the repository, so nothing here has to hold
            // the returned seed — loading it is enough.
            _ = try await loadMarket.execute()
            hasLoaded = true
            bindIfNeeded()
            repository.startLiveUpdates()
        } catch is CancellationError {
            // The screen went away mid-load. Leaving the state untouched avoids flashing
            // an error for something the user did on purpose.
            return
        } catch {
            // A *first* load that fails has nothing to show, so the error takes the screen.
            // A failed refresh does not: the list is still live and still correct, and
            // blanking it would be a worse answer than saying nothing.
            guard !hasLoaded else { return }
            state = .error(error as? AppError ?? .unknown(String(describing: error)))
        }
    }

    func clearSearch() {
        searchSubject.send("")
    }

    /// Stars or unstars a coin.
    ///
    /// The row does not update itself. The write goes to the store, the store republishes,
    /// and the pipeline re-derives every row — a round trip that costs microseconds and is
    /// what keeps Market, Watchlist and Coin Detail from ever disagreeing about a star.
    func toggleStar(_ coinID: String) {
        do {
            try toggleWatch.execute(coinID)
        } catch {
            // A star that silently fails is worse than one that says so — but it must not
            // replace a working market with an error screen either.
            watchError = error as? AppError ?? .unknown(String(describing: error))
        }
    }

    func dismissWatchError() {
        watchError = nil
    }

    // MARK: - The pipeline

    /// Subscribes once, after the first successful load.
    ///
    /// Before the seed arrives there is nothing to derive — binding earlier would publish
    /// an empty list and replace the loading skeleton with "no matches".
    private func bindIfNeeded() {
        guard cancellables.isEmpty else { return }

        // Three streams that describe *the market itself*: the catalogue, the live prices,
        // and which coins are starred. Pairing them first keeps the outer operator at
        // exactly four inputs — `CombineLatest4` is the widest arity Combine offers.
        let market = Publishers.CombineLatest3(
            observeCoins.execute(),
            observeQuotes.execute(),
            observeWatchlist.execute()
        )

        // `debounce` waits for a pause in typing, so "b", "bi", "bit", "bitc" cost one
        // derivation instead of four. `removeDuplicates` then drops the no-op edits that
        // survive it — deleting and retyping the same letter, for instance.
        let query = searchSubject
            .debounce(for: debounceInterval, scheduler: scheduler)
            .removeDuplicates()

        Publishers.CombineLatest4(
            market,
            query,
            sortSubject.removeDuplicates(),
            observeCurrency.execute()
        )
        .map { market, query, sort, currency -> (MarketState, DisplayCurrency) in
            let (coins, snapshot, watchlist) = market
            let rows = Self.buildRows(
                coins: coins,
                quotes: snapshot.quotes,
                directions: snapshot.directions,
                watchlist: watchlist,
                query: query,
                sort: sort
            )
            let state: MarketState = rows.isEmpty
                ? .empty
                : .loaded(Self.render(rows, currency: currency))
            return (state, currency)
        }
        // Not optional. The closure below touches main-actor state, and the compiler
        // cannot prove which thread a publisher delivers on — `receive(on:)` is what
        // makes the assumption true rather than merely unchecked.
        .receive(on: scheduler)
        .sink { [weak self] state, currency in
            self?.currency = currency
            self?.state = state
        }
        .store(in: &cancellables)
    }

    // MARK: - Derivation (pure)

    /// Joins coins to their quotes, filters by the query, and orders the result.
    ///
    /// Static, pure and `nonisolated`: no `self`, no clock, no I/O, and no main-actor
    /// requirement. That is what lets the Combine `map` above call it, and what lets tests
    /// call it with no view model at all.
    nonisolated static func buildRows(
        coins: [Coin],
        quotes: [String: Quote],
        directions: [String: PriceDirection] = [:],
        watchlist: Watchlist = .empty,
        query: String,
        sort: SortOption
    ) -> [MarketCoin] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let rows = coins.compactMap { coin -> MarketCoin? in
            // A coin without a quote cannot be priced, so it is not a market row.
            guard let quote = quotes[coin.id] else { return nil }
            guard matches(coin, query: trimmed) else { return nil }
            return MarketCoin(
                coin: coin,
                quote: quote,
                direction: directions[coin.id] ?? .flat,
                isWatched: watchlist.contains(coin.id)
            )
        }

        return sorted(rows, by: sort)
    }

    /// Formats domain rows for display. Separate from `buildRows` so currency and locale
    /// stay out of the sorting and filtering logic entirely.
    nonisolated static func render(
        _ rows: [MarketCoin],
        currency: DisplayCurrency,
        locale: Locale = .autoupdatingCurrent
    ) -> [CoinRowModel] {
        rows.map { CoinRowModel($0, currency: currency, locale: locale) }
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
    /// Every comparison falls back to rank, because `sorted(by:)` is not a stable sort.
    /// That mattered when prices were static; now that they move, an unstable order would
    /// make rows swap places on every tick for no reason.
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
