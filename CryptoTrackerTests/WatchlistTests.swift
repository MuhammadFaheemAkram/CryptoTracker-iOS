//
//  WatchlistTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import SwiftData
import Testing
@testable import CryptoTracker

/// SwiftData, against a real store.
///
/// Every test builds its **own in-memory container**: no disk, no shared state, no ordering
/// between tests. `.serialized` because the suite drives `@MainActor` types and Swift
/// Testing runs in parallel by default.
///
/// The container is held in a `let` for the lifetime of each test. That is not decoration —
/// a `ModelContext` does not retain its `ModelContainer`, and a container that deallocates
/// leaves the context dangling and traps inside SwiftData with no error message.
@Suite("SwiftData watchlist", .serialized)
@MainActor
struct SwiftDataWatchlistRepositoryTests {

    private func makeRepository() throws -> (SwiftDataWatchlistRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return (SwiftDataWatchlistRepository(container: container), container)
    }

    @Test("A fresh store starts empty")
    func startsEmpty() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        #expect(repository.current.isEmpty)
    }

    @Test("Toggling stars a coin, toggling again unstars it")
    func toggleRoundTrips() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        try repository.toggle("bitcoin")
        #expect(repository.current.contains("bitcoin"))
        #expect(repository.current.count == 1)

        try repository.toggle("bitcoin")
        #expect(!repository.current.contains("bitcoin"))
        #expect(repository.current.isEmpty)
    }

    @Test("Starring the same coin twice does not create a duplicate")
    func noDuplicates() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        try repository.toggle("bitcoin")
        try repository.toggle("ethereum")
        try repository.toggle("bitcoin")     // unstars
        try repository.toggle("bitcoin")     // stars again

        #expect(repository.current.coinIDs.filter { $0 == "bitcoin" }.count == 1)
        #expect(repository.current.count == 2)
    }

    @Test("New stars go to the end, preserving the order coins were added in")
    func ordersByInsertion() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        for id in ["bitcoin", "solana", "ethereum"] {
            try repository.toggle(id)
        }

        #expect(repository.current.coinIDs == ["bitcoin", "solana", "ethereum"])
    }

    @Test("Removing is not a toggle — an unwatched coin stays unwatched")
    func removeIsIdempotent() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        try repository.toggle("bitcoin")
        try repository.remove("bitcoin")
        try repository.remove("bitcoin")     // must not star it back

        #expect(repository.current.isEmpty)
    }

    @Test("Reordering persists")
    func reorderPersists() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let repository = SwiftDataWatchlistRepository(container: container)

        for id in ["bitcoin", "solana", "ethereum"] {
            try repository.toggle(id)
        }
        try repository.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(repository.current.coinIDs == ["ethereum", "bitcoin", "solana"])

        // A second repository over the same store reads what the first wrote.
        let reopened = SwiftDataWatchlistRepository(container: container)
        #expect(reopened.current.coinIDs == ["ethereum", "bitcoin", "solana"])
    }

    @Test("A star added after a reorder lands at the end")
    func insertAfterReorderGoesLast() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        for id in ["bitcoin", "solana", "ethereum"] {
            try repository.toggle(id)
        }
        try repository.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        try repository.toggle("cardano")

        #expect(repository.current.coinIDs == ["ethereum", "bitcoin", "solana", "cardano"])
    }

    @Test("The publisher replays the current list and emits on every change")
    func publisherEmitsOnChange() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        let probe = PublisherProbe(repository.watchlist)
        #expect(probe.count == 1)                       // replayed on subscribe

        try repository.toggle("bitcoin")
        try repository.toggle("solana")
        try repository.remove("bitcoin")

        #expect(probe.count == 4)
        #expect(probe.last?.coinIDs == ["solana"])
    }

    @Test("Two repositories over one container agree")
    func repositoriesShareTheStore() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let first = SwiftDataWatchlistRepository(container: container)
        try first.toggle("bitcoin")

        let second = SwiftDataWatchlistRepository(container: container)
        #expect(second.current.contains("bitcoin"))
    }

    @Test("Each test's store is its own")
    func storesAreIsolated() throws {
        let (first, firstContainer) = try makeRepository()
        let (second, secondContainer) = try makeRepository()
        defer { _ = (firstContainer, secondContainer) }

        try first.toggle("bitcoin")

        #expect(first.current.contains("bitcoin"))
        #expect(second.current.isEmpty)
    }
}

@Suite("Watchlist value")
struct WatchlistValueTests {

    @Test("Membership and order are both available")
    func membershipAndOrder() {
        let watchlist = Watchlist(coinIDs: ["solana", "bitcoin"])

        #expect(watchlist.coinIDs == ["solana", "bitcoin"])
        #expect(watchlist.contains("bitcoin"))
        #expect(!watchlist.contains("ethereum"))
        #expect(watchlist.position(of: "bitcoin") == 1)
        #expect(watchlist.count == 2)
    }

    @Test("The empty watchlist contains nothing")
    func emptyContainsNothing() {
        #expect(Watchlist.empty.isEmpty)
        #expect(!Watchlist.empty.contains("bitcoin"))
    }
}

@Suite("Array reordering")
struct ArrayReorderTests {

    @Test(
        "Offsets follow SwiftUI's onMove semantics",
        arguments: [
            (IndexSet(integer: 0), 2, ["B", "A", "C", "D"]),
            (IndexSet(integer: 3), 0, ["D", "A", "B", "C"]),
            (IndexSet(integer: 1), 4, ["A", "C", "D", "B"]),
            (IndexSet([0, 1]), 4, ["C", "D", "A", "B"])
        ]
    )
    func reorderMatchesSwiftUI(offsets: IndexSet, destination: Int, expected: [String]) {
        #expect(["A", "B", "C", "D"].reordered(fromOffsets: offsets, toOffset: destination) == expected)
    }

    @Test("A move to its own position changes nothing")
    func noOpMove() {
        let items = ["A", "B", "C"]
        #expect(items.reordered(fromOffsets: IndexSet(integer: 1), toOffset: 1) == items)
    }

    @Test("Out-of-range offsets are ignored rather than crashing")
    func outOfRangeOffsets() {
        let items = ["A", "B"]
        #expect(items.reordered(fromOffsets: IndexSet(integer: 9), toOffset: 0) == items)
        #expect(items.reordered(fromOffsets: IndexSet(integer: 0), toOffset: 99) == ["B", "A"])
    }
}

@Suite("Watchlist view model", .serialized)
@MainActor
struct WatchlistViewModelTests {

    private func makeEnvironment() throws -> (WatchlistViewModel, StubMarketRepository, SwiftDataWatchlistRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let watchlist = SwiftDataWatchlistRepository(container: container)
        let market = StubMarketRepository()

        let model = WatchlistViewModel(
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeWatchlist: ObserveWatchlistUseCase(repository: watchlist),
            observeSettings: ObserveSettingsUseCase(repository: makeTestSettingsStore()),
            removeFromWatchlist: RemoveFromWatchlistUseCase(repository: watchlist),
            reorderWatchlist: ReorderWatchlistUseCase(repository: watchlist)
        )
        return (model, market, watchlist, container)
    }

    @Test("Starts empty when nothing is starred")
    func startsEmpty() throws {
        let (model, _, _, container) = try makeEnvironment()
        defer { _ = container }

        #expect(model.state == .empty)
    }

    @Test("Starring a coin makes it appear, priced from the live stream")
    func starredCoinAppears() async throws {
        let (model, market, watchlist, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try watchlist.toggle("solana")

        #expect(await waitUntil { model.state.rows.map(\.id) == ["solana"] })
        #expect(model.state.rows.first?.priceText.contains("148") == true)
    }

    @Test("Rows follow the user's order, not market rank")
    func rowsFollowUserOrder() async throws {
        let (model, market, watchlist, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try watchlist.toggle("aptos")        // rank 4
        try watchlist.toggle("bitcoin")      // rank 1

        #expect(await waitUntil { model.state.rows.count == 2 })
        #expect(model.state.rows.map(\.id) == ["aptos", "bitcoin"])
    }

    @Test("A price tick updates the watchlist rows")
    func tickUpdatesRows() async throws {
        let (model, market, watchlist, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try watchlist.toggle("bitcoin")
        #expect(await waitUntil { !model.state.rows.isEmpty })

        market.move("bitcoin", to: Decimal(string: "70000")!)

        #expect(await waitUntil { model.state.rows.first?.priceText.contains("70,000") == true })
        #expect(model.state.rows.first?.direction == .up)
    }

    @Test("Removing the last coin returns the screen to its empty state")
    func removingLastCoinEmpties() async throws {
        let (model, market, watchlist, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try watchlist.toggle("bitcoin")
        #expect(await waitUntil { !model.state.rows.isEmpty })

        model.remove("bitcoin")

        #expect(await waitUntil { model.state == .empty })
    }

    @Test("A starred coin missing from the catalogue is dropped, not shown blank")
    func unknownCoinIsDropped() async throws {
        let (model, market, watchlist, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try watchlist.toggle("bitcoin")
        try watchlist.toggle("a-coin-that-left-the-seed")

        #expect(await waitUntil { model.state.rows.count == 1 })
        #expect(model.state.rows.map(\.id) == ["bitcoin"])
    }

    @Test("Reordering through the view model persists to the store")
    func reorderPersists() async throws {
        let (model, market, watchlist, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        for id in ["bitcoin", "ethereum", "solana"] {
            try watchlist.toggle(id)
        }
        #expect(await waitUntil { model.state.rows.count == 3 })

        model.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)

        #expect(await waitUntil { model.state.rows.map(\.id) == ["solana", "bitcoin", "ethereum"] })
        #expect(watchlist.current.coinIDs == ["solana", "bitcoin", "ethereum"])
    }
}
