//
//  CoinDetailTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftData
import Testing
@testable import CryptoTracker

/// The chart's buffer is a value type with a pure `appending(_:)`, so its whole contract
/// can be pinned without a stream, a chart, or a clock.
@Suite("Tick history")
struct TickHistoryTests {

    private func point(_ second: TimeInterval, _ price: Decimal) -> PricePoint {
        PricePoint(date: Date(timeIntervalSince1970: second), price: price)
    }

    @Test("Appending accumulates in order")
    func accumulates() {
        let history = TickHistory(capacity: 10)
            .appending(point(0, 100))
            .appending(point(1, 101))
            .appending(point(2, 99))

        #expect(history.count == 3)
        #expect(history.points.map(\.price) == [100, 101, 99])
        #expect(history.latest?.price == 99)
    }

    @Test("The buffer is bounded — the oldest point falls off the front")
    func boundsCapacity() {
        var history = TickHistory(capacity: 3)
        for index in 0..<10 {
            history = history.appending(point(TimeInterval(index), Decimal(index)))
        }

        #expect(history.count == 3)
        #expect(history.points.map(\.price) == [7, 8, 9])
    }

    @Test("A repeated timestamp is ignored, so resubscribing does not double-record a tick")
    func ignoresDuplicateTimestamps() {
        let history = TickHistory(capacity: 10)
            .appending(point(0, 100))
            .appending(point(0, 100))
            .appending(point(0, 555))

        #expect(history.count == 1)
        #expect(history.latest?.price == 100)
    }

    @Test("A single point is not yet plottable")
    func plottableNeedsTwoPoints() {
        #expect(!TickHistory().isPlottable)
        #expect(!TickHistory().appending(point(0, 1)).isPlottable)
        #expect(TickHistory().appending(point(0, 1)).appending(point(1, 2)).isPlottable)
    }

    @Test("Seeding beyond capacity keeps the most recent points")
    func initialiserTrimsToCapacity() {
        let points = (0..<10).map { point(TimeInterval($0), Decimal($0)) }
        let history = TickHistory(capacity: 4, points: points)

        #expect(history.points.map(\.price) == [6, 7, 8, 9])
    }

    @Test("Capacity is never zero, so a buffer always holds something")
    func capacityHasAFloor() {
        let history = TickHistory(capacity: 0).appending(point(0, 42))
        #expect(history.count == 1)
    }
}

@Suite("Chart joining")
struct ChartJoiningTests {
    private let base = Date(timeIntervalSince1970: 1_000_000)

    private func point(_ seconds: TimeInterval, _ price: Decimal) -> PricePoint {
        PricePoint(date: base.addingTimeInterval(seconds), price: price)
    }

    @Test("Live points come after the server's last bucket")
    func liveAfterHistory() {
        let joined = CoinDetailViewModel.joined(history: [point(0, 1), point(60, 2)], live: [point(90, 3)])
        #expect(joined.map(\.price) == [1, 2, 3])
    }

    @Test("A live point older than the last bucket is dropped, so the line never goes back in time")
    func olderLiveDropped() {
        let joined = CoinDetailViewModel.joined(history: [point(0, 1), point(60, 2)], live: [point(30, 9), point(60, 9), point(61, 3)])
        #expect(joined.map(\.price) == [1, 2, 3])
    }

    @Test("With no history yet, the live points are the chart")
    func noHistory() {
        #expect(CoinDetailViewModel.joined(history: [], live: [point(0, 5)]).count == 1)
    }
}

@Suite("Coin detail view model", .serialized)
@MainActor
struct CoinDetailViewModelTests {

    private func makeEnvironment(
        coinID: String = "bitcoin",
        historyCapacity: Int = 60
    ) throws -> (CoinDetailViewModel, StubMarketRepository, SwiftDataWatchlistRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let watchlist = SwiftDataWatchlistRepository(container: container)
        let market = StubMarketRepository()

        let model = CoinDetailViewModel(
            coinID: coinID,
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeWatchlist: ObserveWatchlistUseCase(repository: watchlist),
            observeCurrency: makeCurrencyUseCase(settings: makeTestSettingsStore()),
            observeTransactions: ObserveTransactionsUseCase(repository: SwiftDataPortfolioRepository(container: container)),
            toggleWatch: ToggleWatchUseCase(repository: watchlist),
            repository: market,
            historyCapacity: historyCapacity
        )
        return (model, market, watchlist, container)
    }

    @Test("Starts loading, before the catalogue exists")
    func startsLoading() throws {
        let (model, _, _, container) = try makeEnvironment()
        defer { _ = container }

        #expect(model.state == .loading)
    }

    @Test("Loads the coin once the market seed arrives")
    func loadsCoin() async throws {
        let (model, market, _, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()

        #expect(await waitUntil { model.detail != nil })
        let detail = try #require(model.detail)
        #expect(detail.coin.id == "bitcoin")
        #expect(detail.quote.price == Decimal(string: "67240.50")!)
    }

    @Test("An unknown coin reports not found rather than hanging on the skeleton")
    func unknownCoinIsNotFound() async throws {
        let (model, market, _, container) = try makeEnvironment(coinID: "not-a-coin")
        defer { _ = container }

        _ = try await market.loadSeed()

        #expect(await waitUntil { model.state == .notFound })
    }

    @Test("Each tick appends to the live buffer, so the chart grows")
    func historyGrowsWithTicks() async throws {
        let (model, market, _, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        #expect(await waitUntil { model.detail != nil })
        #expect(model.detail?.history.count == 1)
        #expect(await waitUntil { !model.isLoadingChart })

        market.move("bitcoin", to: Decimal(string: "67300")!)
        market.move("bitcoin", to: Decimal(string: "67250")!)

        #expect(await waitUntil { model.detail?.history.count == 3 })
        #expect(model.chartPoints.map(\.price) == [
            Decimal(string: "67240.50")!, Decimal(string: "67300")!, Decimal(string: "67250")!
        ])
    }

    @Test("The buffer stays bounded however long the screen is open")
    func historyStaysBounded() async throws {
        let (model, market, _, container) = try makeEnvironment(historyCapacity: 4)
        defer { _ = container }

        _ = try await market.loadSeed()
        #expect(await waitUntil { model.detail != nil })

        for step in 1...10 {
            market.move("bitcoin", to: Decimal(67_000 + step))
        }

        #expect(await waitUntil { model.detail?.history.count == 4 })
        #expect(model.detail?.history.latest?.price == Decimal(67_010))
    }

    @Test("The header reports the direction of the last move")
    func directionFollowsTheLastTick() async throws {
        let (model, market, _, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        #expect(await waitUntil { model.detail != nil })

        market.move("bitcoin", to: Decimal(string: "70000")!)
        #expect(await waitUntil { model.detail?.direction == .up })

        market.move("bitcoin", to: Decimal(string: "60000")!)
        #expect(await waitUntil { model.detail?.direction == .down })
    }

    @Test("Each range loads the server's chart; Live adds the ticks, the others the current price")
    func rangesLoadFromServer() async throws {
        let (model, market, _, container) = try makeEnvironment()
        defer { _ = container }
        let old = Date(timeIntervalSince1970: -3600)
        market.chartResult = .success([
            PricePoint(date: old, price: 60_000),
            PricePoint(date: old.addingTimeInterval(60), price: 61_000)
        ])

        _ = try await market.loadSeed()
        #expect(await waitUntil { model.detail != nil && !model.isLoadingChart })
        #expect(market.chartRequests == [.live])
        #expect(model.chartPoints.count == 3) // two buckets + the live tick

        model.range = .week
        #expect(await waitUntil { market.chartRequests == [.live, .week] && !model.isLoadingChart })
        #expect(model.chartPoints.map(\.price) == [60_000, 61_000, Decimal(string: "67240.50")!])
    }

    @Test("A chart that fails to load says so, and retrying asks again")
    func chartFailure() async throws {
        let (model, market, _, container) = try makeEnvironment()
        defer { _ = container }
        market.chartResult = .failure(.network)
        _ = try await market.loadSeed()

        #expect(await waitUntil { model.chartError == .network })
        market.chartResult = .success([])
        model.retryChart()
        #expect(await waitUntil { model.chartError == nil && !model.isLoadingChart })
    }

    @Test("Prices are converted into the chosen currency")
    func convertedPrices() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let watchlist = SwiftDataWatchlistRepository(container: container)
        let market = StubMarketRepository()
        let model = CoinDetailViewModel(
            coinID: "bitcoin",
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeWatchlist: ObserveWatchlistUseCase(repository: watchlist),
            observeCurrency: makeCurrencyUseCase(settings: makeTestSettingsStore(currency: .jpy)),
            observeTransactions: ObserveTransactionsUseCase(repository: SwiftDataPortfolioRepository(container: container)),
            toggleWatch: ToggleWatchUseCase(repository: watchlist),
            repository: market
        )
        _ = try await market.loadSeed()
        #expect(await waitUntil { model.detail != nil && !model.isLoadingChart })

        #expect(model.currency.code == "JPY")
        #expect(model.chartPoints.last?.price == Decimal(string: "67240.50")! * 150)
    }

    @Test("What the person holds of the coin comes from the ledger")
    func heldAmount() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let watchlist = SwiftDataWatchlistRepository(container: container)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        let market = StubMarketRepository()
        let model = CoinDetailViewModel(
            coinID: "bitcoin",
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeWatchlist: ObserveWatchlistUseCase(repository: watchlist),
            observeCurrency: makeCurrencyUseCase(settings: makeTestSettingsStore()),
            observeTransactions: ObserveTransactionsUseCase(repository: portfolio),
            toggleWatch: ToggleWatchUseCase(repository: watchlist),
            repository: market
        )
        #expect(model.heldAmount == nil)

        try portfolio.save(.fixture(amount: 2, executedAt: Date(timeIntervalSince1970: 1)))
        try portfolio.save(.fixture(type: .sell, amount: Decimal(string: "0.5")!, executedAt: Date(timeIntervalSince1970: 2)))

        #expect(await waitUntil { model.heldAmount == Decimal(string: "1.5")! })
    }

    @Test("Starring from detail reaches the store and comes back through the stream")
    func starringRoundTrips() async throws {
        let (model, market, watchlist, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        #expect(await waitUntil { model.detail != nil })
        #expect(model.detail?.isWatched == false)

        model.toggleStar()

        #expect(await waitUntil { model.detail?.isWatched == true })
        #expect(watchlist.current.contains("bitcoin"))

        model.toggleStar()
        #expect(await waitUntil { model.detail?.isWatched == false })
    }
}
