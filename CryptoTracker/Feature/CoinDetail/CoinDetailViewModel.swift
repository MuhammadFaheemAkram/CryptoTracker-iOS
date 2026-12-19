//
//  CoinDetailViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Everything the detail screen renders.
struct CoinDetail: Equatable {
    let coin: Coin
    let quote: Quote
    let direction: PriceDirection
    let isWatched: Bool
    let history: TickHistory
}

/// Phase 7A: where the selected range's history stands.
enum ChartLoadState: Equatable {
    case loading
    /// In USD, oldest first, closed buckets only.
    case loaded([PricePoint])
    case failed(AppError)
}

enum CoinDetailState: Equatable {
    case loading
    case loaded(CoinDetail)
    case notFound
}

/// Drives Coin Detail.
///
/// The chart's live range is built by a second `scan` — the first, in `ObserveQuotesUseCase`,
/// derives direction from consecutive snapshots; this one accumulates one coin's prices
/// into a bounded buffer:
///
/// ```text
/// quotes ──[snapshot]──[snapshot]──[snapshot]──▶
///              │            │           │
///            scan         scan        scan       carries the buffer forward
///              ▼            ▼           ▼
///          [1 point]   [2 points]  [3 points]    the chart grows as you watch
/// ```
///
/// Both scans exist for the same reason: the interesting value is a function of the
/// stream's history, not of any one element.
@MainActor
@Observable
final class CoinDetailViewModel {
    let coinID: String

    private(set) var state: CoinDetailState = .loading
    private(set) var currency: DisplayCurrency
    /// Phase 7A: each range is the server's chart; changing it loads that range.
    var range: ChartRange = .live {
        didSet { if range != oldValue { loadChart() } }
    }
    private(set) var chartState: ChartLoadState = .loading
    /// Phase 7A: how much of this coin the person holds (from the ledger), nil when none.
    private(set) var heldAmount: Decimal?

    /// A failed star, surfaced as a transient alert.
    var actionError: AppError?

    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeWatchlist: ObserveWatchlistUseCase
    private let observeCurrency: ObserveDisplayCurrencyUseCase
    private let observeTransactions: ObserveTransactionsUseCase
    private let toggleWatch: ToggleWatchUseCase
    private let repository: MarketRepository
    private var chartTask: Task<Void, Never>?
    private let historyCapacity: Int
    private let scheduler: DispatchQueue

    private var cancellables = Set<AnyCancellable>()
    private let signedIn: () -> Bool

    /// Phase 7B: "Set price alert" needs an account (the server holds alerts). Read when tapped, so a closure
    /// is enough: the button looks the same either way.
    var isSignedIn: Bool { signedIn() }

    init(
        coinID: String,
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeWatchlist: ObserveWatchlistUseCase,
        observeCurrency: ObserveDisplayCurrencyUseCase,
        observeTransactions: ObserveTransactionsUseCase,
        toggleWatch: ToggleWatchUseCase,
        repository: MarketRepository,
        historyCapacity: Int = 60,
        scheduler: DispatchQueue = .main,
        signedIn: @escaping () -> Bool = { false }
    ) {
        self.signedIn = signedIn
        self.coinID = coinID
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeWatchlist = observeWatchlist
        self.observeCurrency = observeCurrency
        self.observeTransactions = observeTransactions
        self.toggleWatch = toggleWatch
        self.repository = repository
        self.currency = observeCurrency.current
        self.historyCapacity = historyCapacity
        self.scheduler = scheduler
        bind()
        loadChart()
    }

    // MARK: - Derived view data

    var detail: CoinDetail? {
        if case .loaded(let detail) = state { return detail }
        return nil
    }

    /// The points the chart plots for the selected range, in the display currency: the server's closed
    /// buckets, then the live prices after the last one (for Live, every tick since the screen opened; for
    /// the others, the current price), because the last bucket is up to one bucket old.
    var chartPoints: [PricePoint] {
        guard let detail, case .loaded(let history) = chartState else { return [] }
        let live = range == .live ? detail.history.points : [PricePoint(date: detail.quote.updatedAt, price: detail.quote.price)]
        return Self.joined(history: history, live: live).map {
            PricePoint(date: $0.date, price: currency.fromUSD($0.price))
        }
    }

    /// True while the selected range is on its way and nothing can be drawn yet.
    var isLoadingChart: Bool {
        chartState == .loading
    }

    var chartError: AppError? {
        if case .failed(let error) = chartState { return error }
        return nil
    }

    func retryChart() {
        loadChart()
    }

    /// Loads the selected range. A range picked while another is loading cancels the older request: its
    /// answer must never land on the newer range's chart.
    private func loadChart() {
        chartTask?.cancel()
        chartState = .loading
        let range = self.range
        let coinID = self.coinID
        chartTask = Task { [weak self, repository] in
            do {
                let points = try await repository.loadChart(coinID: coinID, range: range)
                guard !Task.isCancelled else { return }
                self?.chartState = .loaded(points)
            } catch is CancellationError {
                // A newer range took over.
            } catch {
                guard !Task.isCancelled else { return }
                self?.chartState = .failed(error as? AppError ?? .network)
            }
        }
    }

    // MARK: - Intents

    func toggleStar() {
        do {
            try toggleWatch.execute(coinID)
        } catch {
            actionError = error as? AppError ?? .unknown(String(describing: error))
        }
    }

    func dismissError() {
        actionError = nil
    }

    // MARK: - The pipeline

    private func bind() {
        // One scan, not two subscriptions.
        //
        // Deriving the buffer in a separate chain off the same publisher would have
        // `CombineLatest` fire twice per tick — once for the new quote, once for the new
        // buffer — leaving a frame where the chart is one point behind the header. Carrying
        // both through a single accumulator keeps them in step by construction.
        let capacity = historyCapacity
        let coinID = self.coinID

        let stream = observeQuotes.execute()
            .scan(
                (snapshot: QuoteSnapshot.empty, history: TickHistory(capacity: capacity))
            ) { state, snapshot in
                guard let quote = snapshot.quotes[coinID] else {
                    return (snapshot, state.history)
                }
                let point = PricePoint(date: quote.updatedAt, price: quote.price)
                return (snapshot, state.history.appending(point))
            }

        Publishers.CombineLatest4(
            observeCoins.execute(),
            stream,
            observeWatchlist.execute(),
            observeCurrency.execute()
        )
        .map { coins, stream, watchlist, currency -> (CoinDetailState, DisplayCurrency) in
            guard
                let coin = coins.first(where: { $0.id == coinID }),
                let quote = stream.snapshot.quotes[coinID]
            else {
                // Before the seed loads there is no catalogue at all, which is "not yet"
                // rather than "no such coin" — the view keeps its skeleton.
                return (coins.isEmpty ? .loading : .notFound, currency)
            }

            return (
                .loaded(
                    CoinDetail(
                        coin: coin,
                        quote: quote,
                        direction: stream.snapshot.direction(for: coinID),
                        isWatched: watchlist.contains(coinID),
                        history: stream.history
                    )
                ),
                currency
            )
        }
        .receive(on: scheduler)
        .sink { [weak self] state, currency in
            self?.currency = currency
            self?.state = state
        }
        .store(in: &cancellables)

        observeTransactions.execute()
            .map { transactions -> Decimal? in
                let mine = transactions.filter { $0.coinID == coinID }
                let entries = PortfolioCalculator.entries(mine, rates: .empty, currency: .usd).entries
                guard let amount = (try? Ledger.replay(entries))?.first?.amount, amount > 0 else { return nil }
                return amount
            }
            .removeDuplicates()
            .receive(on: scheduler)
            .sink { [weak self] amount in self?.heldAmount = amount }
            .store(in: &cancellables)
    }

    // MARK: - Pure helpers

    /// The server's history, then only the live points newer than its last bucket (an older tick would draw
    /// the line backwards in time).
    nonisolated static func joined(history: [PricePoint], live: [PricePoint]) -> [PricePoint] {
        guard let last = history.last?.date else { return live }
        return history + live.filter { $0.date > last }
    }

}
