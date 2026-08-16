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

@Suite("Weekly chart points")
struct WeeklyPointsTests {
    private let end = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("The seeded series is spread across the week, ending at the current tick")
    func spreadsAcrossTheWeek() throws {
        let points = CoinDetailViewModel.weeklyPoints(from: [1, 2, 3, 4, 5], endingAt: end)

        #expect(points.count == 5)
        #expect(try #require(points.last).date == end)
        #expect(try #require(points.first).date == end.addingTimeInterval(-7 * 24 * 3600))
        #expect(points.map(\.price) == [1, 2, 3, 4, 5])
    }

    @Test("Timestamps are evenly spaced and strictly increasing")
    func timestampsAreOrdered() {
        let points = CoinDetailViewModel.weeklyPoints(from: Array(repeating: 1.0, count: 24), endingAt: end)
        let gaps = zip(points, points.dropFirst()).map { $1.date.timeIntervalSince($0.date) }

        #expect(points.count == 24)
        #expect(gaps.allSatisfy { $0 > 0 })
        #expect(Set(gaps.map { ($0 * 1000).rounded() }).count == 1)
    }

    @Test("Degenerate series do not crash")
    func degenerateSeries() {
        #expect(CoinDetailViewModel.weeklyPoints(from: [], endingAt: end).isEmpty)
        #expect(CoinDetailViewModel.weeklyPoints(from: [42], endingAt: end).count == 1)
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
            observeSettings: ObserveSettingsUseCase(repository: makeTestSettingsStore()),
            toggleWatch: ToggleWatchUseCase(repository: watchlist),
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
        #expect(model.isCollectingTicks)

        market.move("bitcoin", to: Decimal(string: "67300")!)
        market.move("bitcoin", to: Decimal(string: "67250")!)

        #expect(await waitUntil { model.detail?.history.count == 3 })
        #expect(!model.isCollectingTicks)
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

    @Test("The 7-day range plots the seeded series, not the live buffer")
    func weekRangeUsesSeedSeries() async throws {
        let (model, market, _, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        #expect(await waitUntil { model.detail != nil })

        model.range = .live
        #expect(model.chartPoints.count == 1)

        model.range = .week
        #expect(model.chartPoints.count == TestMarket.coins[0].sparkline.count)
        #expect(!model.isCollectingTicks)     // the week range is always plottable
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
