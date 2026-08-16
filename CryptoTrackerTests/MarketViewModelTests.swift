//
//  MarketViewModelTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftData
import Testing
@testable import CryptoTracker

/// `buildRows` is pure and static, so the derivation can be tested with no view model at
/// all — which is also why the Combine `map` in the pipeline can call the same function.
@Suite("Market row derivation")
struct MarketRowDerivationTests {

    private func rows(
        query: String = "",
        sort: SortOption = .rank,
        directions: [String: PriceDirection] = [:]
    ) -> [MarketCoin] {
        MarketViewModel.buildRows(
            coins: TestMarket.coins,
            quotes: TestMarket.quotes,
            directions: directions,
            query: query,
            sort: sort
        )
    }

    @Test("An empty query keeps the whole market")
    func noQueryKeepsEverything() {
        #expect(rows().count == TestMarket.coins.count)
    }

    @Test("Coins are joined to their own quotes")
    func joinsQuotes() throws {
        let bitcoin = try #require(rows().first { $0.id == "bitcoin" })
        #expect(bitcoin.quote.price == Decimal(string: "67240.50")!)
        #expect(bitcoin.quote.change24hPct == 2.41)
    }

    @Test("Scan-derived directions are carried onto the rows")
    func carriesDirections() throws {
        let derived = rows(directions: ["bitcoin": .up, "ethereum": .down])

        #expect(try #require(derived.first { $0.id == "bitcoin" }).direction == .up)
        #expect(try #require(derived.first { $0.id == "ethereum" }).direction == .down)
        // A coin the scan said nothing about must not flash.
        #expect(try #require(derived.first { $0.id == "solana" }).direction == .flat)
    }

    @Test("A coin with no quote is dropped rather than shown unpriced")
    func dropsCoinsWithoutQuotes() {
        let derived = MarketViewModel.buildRows(
            coins: TestMarket.coins,
            quotes: ["bitcoin": TestMarket.quotes["bitcoin"]!],
            query: "",
            sort: .rank
        )
        #expect(derived.map(\.id) == ["bitcoin"])
    }

    @Test("Search matches names and tickers, ignoring case")
    func searchMatchesNameAndSymbol() {
        #expect(rows(query: "sol").map(\.id) == ["solana"])
        #expect(rows(query: "SOL").map(\.id) == ["solana"])
        #expect(rows(query: "ethere").map(\.id) == ["ethereum"])
        #expect(rows(query: "eth").map(\.id) == ["ethereum"])
    }

    @Test("Surrounding whitespace does not defeat a search")
    func searchTrimsWhitespace() {
        #expect(rows(query: "  solana  ").map(\.id) == ["solana"])
        #expect(rows(query: "   ").count == TestMarket.coins.count)
    }

    @Test("A search with no matches derives no rows")
    func searchCanMatchNothing() {
        #expect(rows(query: "zzzz").isEmpty)
    }

    @Test("Rank sorts ascending — smallest rank is the largest coin")
    func sortByRank() {
        #expect(rows(sort: .rank).map(\.id) == ["bitcoin", "ethereum", "solana", "aptos"])
    }

    @Test("Price sorts highest first")
    func sortByPrice() {
        #expect(rows(sort: .price).map(\.id) == ["bitcoin", "ethereum", "solana", "aptos"])
    }

    @Test("24h change sorts biggest gainers first")
    func sortByChange() {
        #expect(rows(sort: .change24h).map(\.id) == ["solana", "bitcoin", "ethereum", "aptos"])
    }

    @Test("Name sorts alphabetically")
    func sortByName() {
        #expect(rows(sort: .name).map(\.id) == ["aptos", "bitcoin", "ethereum", "solana"])
    }

    @Test("Sorting and searching compose")
    func sortAppliesToFilteredRows() {
        #expect(rows(query: "a", sort: .name).map(\.id) == ["aptos", "solana"])
    }

    @Test("Ties fall back to rank, so the order never wobbles between ticks")
    func tiesAreBrokenByRank() {
        let coins = [
            Coin.fixture(id: "a", symbol: "a", name: "Alpha", rank: 3),
            Coin.fixture(id: "b", symbol: "b", name: "Alpha", rank: 1),
            Coin.fixture(id: "c", symbol: "c", name: "Alpha", rank: 2)
        ]
        let quotes = Dictionary(
            uniqueKeysWithValues: coins.map { ($0.id, Quote.fixture(coinID: $0.id, price: 10, change24hPct: 1)) }
        )

        for option in SortOption.allCases {
            let ids = MarketViewModel.buildRows(coins: coins, quotes: quotes, query: "", sort: option)
                .map(\.id)
            #expect(ids == ["b", "c", "a"], "\(option) did not fall back to rank")
        }
    }
}

@Suite("Market row rendering")
struct MarketRenderingTests {
    private let usd = Locale(identifier: "en_US")

    private var domainRows: [MarketCoin] {
        MarketViewModel.buildRows(
            coins: TestMarket.coins,
            quotes: TestMarket.quotes,
            query: "bitcoin",
            sort: .rank
        )
    }

    @Test("Rendering formats the price in the requested currency")
    func rendersCurrency() throws {
        let dollars = MarketViewModel.render(domainRows, currency: .usd, locale: usd)
        let pounds = MarketViewModel.render(domainRows, currency: .gbp, locale: usd)

        #expect(try #require(dollars.first).priceText == "$67,240.50")
        #expect(try #require(pounds.first).priceText == "£67,240.50")
    }

    @Test("Rendering carries identity, direction and change through unchanged")
    func rendersMetadata() throws {
        let rendered = MarketViewModel.render(
            MarketViewModel.buildRows(
                coins: TestMarket.coins,
                quotes: TestMarket.quotes,
                directions: ["bitcoin": .up],
                query: "bitcoin",
                sort: .rank
            ),
            currency: .usd,
            locale: usd
        )
        let row = try #require(rendered.first)

        #expect(row.id == "bitcoin")
        #expect(row.symbol == "BTC")
        #expect(row.direction == .up)
        #expect(row.changePercent == 2.41)
    }
}

/// The pipeline is asynchronous by construction — `debounce` and `receive(on:)` both hop
/// through the main queue — so every assertion here waits, and every wait is bounded.
@Suite("Market view model", .serialized)
@MainActor
struct MarketViewModelTests {

    /// The watchlist store is real — in-memory SwiftData — because the star's whole point
    /// is the round trip through it. The container is returned so the caller can hold it:
    /// a `ModelContext` does not retain its `ModelContainer`.
    private func makeViewModel(
        repository: StubMarketRepository = StubMarketRepository()
    ) throws -> (MarketViewModel, SwiftDataWatchlistRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let watchlist = SwiftDataWatchlistRepository(container: container)

        let model = MarketViewModel(
            loadMarket: LoadMarketUseCase(repository: repository),
            observeCoins: ObserveCoinsUseCase(repository: repository),
            observeQuotes: ObserveQuotesUseCase(repository: repository),
            observeWatchlist: ObserveWatchlistUseCase(repository: watchlist),
            toggleWatch: ToggleWatchUseCase(repository: watchlist),
            repository: repository,
            // No debounce window in tests: the coalescing itself is covered by
            // `SearchDebounceTests`, and waiting 300 ms per assertion here would only make
            // the suite slow.
            debounceInterval: .zero
        )
        return (model, watchlist, container)
    }

    private func loaded(
        _ repository: StubMarketRepository = StubMarketRepository()
    ) async throws -> (MarketViewModel, SwiftDataWatchlistRepository, ModelContainer) {
        let (model, watchlist, container) = try makeViewModel(repository: repository)
        await model.load()
        _ = await waitUntil { !model.state.rows.isEmpty }
        return (model, watchlist, container)
    }

    @Test("Starts in the loading state")
    func startsLoading() throws {
        let (model, _, container) = try makeViewModel()
        defer { _ = container }

        #expect(model.state == .loading)
    }

    @Test("A successful load produces rows in rank order")
    func loadSucceeds() async throws {
        let (model, _, container) = try await loaded()
        defer { _ = container }

        #expect(model.state.rows.map(\.id) == ["bitcoin", "ethereum", "solana", "aptos"])
    }

    @Test("Loading starts the live market")
    func loadStartsTheTicker() async throws {
        let repository = StubMarketRepository()
        let (_, _, container) = try await loaded(repository)
        defer { _ = container }

        #expect(repository.isLive)
        #expect(repository.startCount == 1)
    }

    @Test("A failed first load surfaces the error rather than an empty list")
    func loadFails() async throws {
        let (model, _, container) = try makeViewModel(repository: StubMarketRepository(failure: .network))
        defer { _ = container }

        await model.load()

        #expect(model.state == .error(.network))
    }

    @Test("Retrying after a failure recovers")
    func retryRecovers() async throws {
        let (failing, _, failingContainer) = try makeViewModel(
            repository: StubMarketRepository(failure: .network)
        )
        await failing.load()
        #expect(failing.state == .error(.network))

        let (recovered, _, container) = try await loaded()
        defer { _ = (container, failingContainer) }

        #expect(recovered.state.rows.count == 4)
    }

    @Test("A price tick re-derives the rows through the pipeline")
    func tickRederives() async throws {
        let repository = StubMarketRepository()
        let (model, _, container) = try await loaded(repository)
        defer { _ = container }

        repository.move("bitcoin", to: Decimal(string: "70000")!)

        #expect(await waitUntil { model.state.rows.first?.priceText.contains("70,000") == true })
        let bitcoin = try #require(model.state.rows.first)
        #expect(bitcoin.direction == .up)
    }

    @Test("A falling price flashes down")
    func fallingTickIsDown() async throws {
        let repository = StubMarketRepository()
        let (model, _, container) = try await loaded(repository)
        defer { _ = container }

        repository.move("bitcoin", to: Decimal(string: "60000")!)

        #expect(await waitUntil { model.state.rows.first?.direction == .down })
    }

    @Test("Typing a query re-derives the rows")
    func searchRederives() async throws {
        let (model, _, container) = try await loaded()
        defer { _ = container }

        model.searchText = "sol"
        #expect(await waitUntil { model.state.rows.map(\.id) == ["solana"] })

        model.searchText = ""
        #expect(await waitUntil { model.state.rows.count == 4 })
    }

    @Test("A search that matches nothing lands in the empty state, not an empty list")
    func searchProducesEmptyState() async throws {
        let (model, _, container) = try await loaded()
        defer { _ = container }

        model.searchText = "zzzz"

        #expect(await waitUntil { model.state == .empty })
    }

    @Test("Changing the sort order re-derives the rows")
    func sortRederives() async throws {
        let (model, _, container) = try await loaded()
        defer { _ = container }

        model.sortOption = .change24h
        #expect(await waitUntil { model.state.rows.first?.id == "solana" })

        model.sortOption = .name
        #expect(await waitUntil { model.state.rows.first?.id == "aptos" })
    }

    @Test("Changing the currency reformats every price without another load")
    func currencyRederives() async throws {
        let repository = StubMarketRepository()
        let (model, _, container) = try await loaded(repository)
        defer { _ = container }

        model.setCurrency(.gbp)

        #expect(await waitUntil { model.state.rows.first?.priceText.contains("£") == true })
        // The list was re-rendered, not re-fetched.
        #expect(repository.startCount == 1)
    }

    @Test("Search and sort compose without either resetting the other")
    func searchAndSortCompose() async throws {
        let (model, _, container) = try await loaded()
        defer { _ = container }

        model.sortOption = .name
        model.searchText = "a"

        #expect(await waitUntil { model.state.rows.map(\.id) == ["aptos", "solana"] })
        #expect(model.sortOption == .name)
        #expect(model.searchText == "a")
    }

    @Test("A tick keeps the active search and sort applied")
    func tickPreservesSearchAndSort() async throws {
        let repository = StubMarketRepository()
        let (model, _, container) = try await loaded(repository)
        defer { _ = container }

        model.searchText = "sol"
        #expect(await waitUntil { model.state.rows.map(\.id) == ["solana"] })

        repository.move("bitcoin", to: Decimal(string: "70000")!)
        await settle()

        // Bitcoin moved, but it does not match the query — the filter still holds.
        #expect(model.state.rows.map(\.id) == ["solana"])
    }

    @Test("Searching before the load completes does not overwrite the loading state")
    func searchBeforeLoadIsIgnored() async throws {
        let (model, _, container) = try makeViewModel()
        defer { _ = container }

        model.searchText = "bitcoin"
        await settle()

        #expect(model.state == .loading)
    }

    @Test("Searching after a failed first load leaves the error on screen")
    func searchAfterFailureKeepsError() async throws {
        let (model, _, container) = try makeViewModel(repository: StubMarketRepository(failure: .network))
        defer { _ = container }

        await model.load()
        model.searchText = "bitcoin"
        await settle()

        #expect(model.state == .error(.network))
    }

    @Test("A failed refresh keeps the live list instead of blanking it")
    func failedRefreshKeepsRows() async throws {
        let repository = StubMarketRepository()
        let (model, _, container) = try await loaded(repository)
        defer { _ = container }

        #expect(model.state.rows.count == 4)

        repository.result = .failure(.network)
        await model.load()
        await settle()

        #expect(model.state.rows.count == 4)
    }

    // MARK: - Watchlist

    @Test("Starring a coin fills its star, via the store rather than in place")
    func starringMarksTheRow() async throws {
        let (model, watchlist, container) = try await loaded()
        defer { _ = container }

        #expect(model.state.rows.allSatisfy { !$0.isWatched })

        model.toggleStar("solana")

        #expect(await waitUntil { model.state.rows.first { $0.id == "solana" }?.isWatched == true })
        #expect(watchlist.current.contains("solana"))
        // Only that row changed.
        #expect(model.state.rows.filter(\.isWatched).map(\.id) == ["solana"])
    }

    @Test("Unstarring clears it again")
    func unstarringClearsTheRow() async throws {
        let (model, _, container) = try await loaded()
        defer { _ = container }

        model.toggleStar("bitcoin")
        #expect(await waitUntil { model.state.rows.first?.isWatched == true })

        model.toggleStar("bitcoin")
        #expect(await waitUntil { model.state.rows.first?.isWatched == false })
    }

    @Test("A star set elsewhere reaches the market list through the stream")
    func externalStarReachesTheList() async throws {
        let (model, watchlist, container) = try await loaded()
        defer { _ = container }

        // Coin Detail writes through the same repository; the market list finds out the
        // same way it would from its own star.
        try watchlist.toggle("ethereum")

        #expect(await waitUntil { model.state.rows.first { $0.id == "ethereum" }?.isWatched == true })
    }

    @Test("A price tick does not disturb watch state")
    func tickPreservesWatchState() async throws {
        let repository = StubMarketRepository()
        let (model, _, container) = try await loaded(repository)
        defer { _ = container }

        model.toggleStar("bitcoin")
        #expect(await waitUntil { model.state.rows.first?.isWatched == true })

        repository.move("bitcoin", to: Decimal(string: "70000")!)
        await settle()

        #expect(model.state.rows.first?.isWatched == true)
    }
}
