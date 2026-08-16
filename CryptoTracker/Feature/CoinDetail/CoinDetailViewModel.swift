//
//  CoinDetailViewModel.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Which slice of history the chart is showing.
enum ChartRange: String, CaseIterable, Identifiable, Sendable {
    /// Ticks accumulated since the screen opened. Grows while you watch it.
    case live
    /// The seeded seven-day series. Full from the moment the screen appears.
    case week

    var id: String { rawValue }

    var title: String {
        switch self {
        case .live: "Live"
        case .week: "7D"
        }
    }
}

/// Everything the detail screen renders.
struct CoinDetail: Equatable {
    let coin: Coin
    let quote: Quote
    let direction: PriceDirection
    let isWatched: Bool
    let history: TickHistory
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
    private(set) var currency: Currency
    var range: ChartRange = .live

    /// A failed star, surfaced as a transient alert.
    var actionError: AppError?

    private let observeCoins: ObserveCoinsUseCase
    private let observeQuotes: ObserveQuotesUseCase
    private let observeWatchlist: ObserveWatchlistUseCase
    private let observeSettings: ObserveSettingsUseCase
    private let toggleWatch: ToggleWatchUseCase
    private let historyCapacity: Int
    private let scheduler: DispatchQueue

    private var cancellables = Set<AnyCancellable>()

    init(
        coinID: String,
        observeCoins: ObserveCoinsUseCase,
        observeQuotes: ObserveQuotesUseCase,
        observeWatchlist: ObserveWatchlistUseCase,
        observeSettings: ObserveSettingsUseCase,
        toggleWatch: ToggleWatchUseCase,
        historyCapacity: Int = 60,
        scheduler: DispatchQueue = .main
    ) {
        self.coinID = coinID
        self.observeCoins = observeCoins
        self.observeQuotes = observeQuotes
        self.observeWatchlist = observeWatchlist
        self.observeSettings = observeSettings
        self.toggleWatch = toggleWatch
        self.currency = observeSettings.current.currency
        self.historyCapacity = historyCapacity
        self.scheduler = scheduler
        bind()
    }

    // MARK: - Derived view data

    var detail: CoinDetail? {
        if case .loaded(let detail) = state { return detail }
        return nil
    }

    /// The points the chart plots for the selected range.
    var chartPoints: [PricePoint] {
        guard let detail else { return [] }
        switch range {
        case .live:
            return detail.history.points
        case .week:
            return Self.weeklyPoints(from: detail.coin.sparkline, endingAt: detail.quote.updatedAt)
        }
    }

    /// True while the live range has too few ticks to draw a line.
    var isCollectingTicks: Bool {
        range == .live && (detail?.history.isPlottable == false)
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
            observeSettings.currency()
        )
        .map { coins, stream, watchlist, currency -> (CoinDetailState, Currency) in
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
    }

    // MARK: - Pure helpers

    /// Spreads the seeded 7-day series across real timestamps so it can share an axis with
    /// live ticks.
    ///
    /// The seed carries prices without times — 24 evenly spaced samples over a week is what
    /// they represent, so that is what they are given.
    nonisolated static func weeklyPoints(
        from sparkline: [Double],
        endingAt end: Date,
        span: TimeInterval = 7 * 24 * 3600
    ) -> [PricePoint] {
        guard sparkline.count > 1 else {
            return sparkline.map { PricePoint(date: end, price: Decimal($0)) }
        }

        let step = span / Double(sparkline.count - 1)
        return sparkline.enumerated().map { index, value in
            PricePoint(
                date: end.addingTimeInterval(-span + Double(index) * step),
                price: Decimal(value)
            )
        }
    }
}
