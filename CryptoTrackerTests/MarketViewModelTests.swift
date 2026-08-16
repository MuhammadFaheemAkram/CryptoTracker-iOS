//
//  MarketViewModelTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import Testing
@testable import CryptoTracker

/// `buildRows` is pure and static, so the derivation can be tested with no view model at
/// all — which is also why Phase 3 can hand the identical function to a Combine `map`.
@Suite("Market row derivation")
struct MarketRowDerivationTests {

    private func rows(query: String = "", sort: SortOption = .rank) -> [MarketCoin] {
        MarketViewModel.buildRows(
            coins: TestMarket.coins,
            quotes: TestMarket.quotes,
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
        let derived = rows(query: "a", sort: .name)   // Aptos, Cardano-less set: Aptos, Solana
        #expect(derived.map(\.id) == ["aptos", "solana"])
    }

    @Test("Ties fall back to rank, so the order never wobbles between renders")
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

@Suite("Market view model", .serialized)
@MainActor
struct MarketViewModelTests {

    private func makeViewModel(
        repository: MarketRepository = StubMarketRepository()
    ) -> MarketViewModel {
        MarketViewModel(loadMarket: LoadMarketUseCase(repository: repository))
    }

    @Test("Starts in the loading state")
    func startsLoading() {
        #expect(makeViewModel().state == .loading)
    }

    @Test("A successful load produces rows in rank order")
    func loadSucceeds() async {
        let model = makeViewModel()
        await model.load()

        #expect(model.state.rows.map(\.id) == ["bitcoin", "ethereum", "solana", "aptos"])
    }

    @Test("A failed load surfaces the error rather than an empty list")
    func loadFails() async {
        let model = makeViewModel(repository: StubMarketRepository(failure: .network))
        await model.load()

        #expect(model.state == .error(.network))
    }

    @Test("Retrying after a failure recovers")
    func retryRecovers() async {
        let model = makeViewModel(repository: StubMarketRepository(failure: .network))
        await model.load()
        #expect(model.state == .error(.network))

        let recovered = makeViewModel()
        await recovered.load()
        #expect(recovered.state.rows.count == 4)
    }

    @Test("Typing a query re-derives the rows")
    func searchRederives() async {
        let model = makeViewModel()
        await model.load()

        model.searchText = "sol"
        #expect(model.state.rows.map(\.id) == ["solana"])

        model.searchText = ""
        #expect(model.state.rows.count == 4)
    }

    @Test("A search that matches nothing lands in the empty state, not an empty list")
    func searchProducesEmptyState() async {
        let model = makeViewModel()
        await model.load()

        model.searchText = "zzzz"
        #expect(model.state == .empty)
    }

    @Test("Changing the sort order re-derives the rows")
    func sortRederives() async {
        let model = makeViewModel()
        await model.load()

        model.sortOption = .change24h
        #expect(model.state.rows.first?.id == "solana")

        model.sortOption = .name
        #expect(model.state.rows.first?.id == "aptos")
    }

    @Test("Search and sort compose without either resetting the other")
    func searchAndSortCompose() async {
        let model = makeViewModel()
        await model.load()

        model.sortOption = .name
        model.searchText = "a"

        #expect(model.state.rows.map(\.id) == ["aptos", "solana"])
        #expect(model.sortOption == .name)
        #expect(model.searchText == "a")
    }

    @Test("Searching before the load completes does not overwrite the loading state")
    func searchBeforeLoadIsIgnored() {
        let model = makeViewModel()

        model.searchText = "bitcoin"

        #expect(model.state == .loading)
    }

    @Test("Searching after a failure leaves the error on screen")
    func searchAfterFailureKeepsError() async {
        let model = makeViewModel(repository: StubMarketRepository(failure: .network))
        await model.load()

        model.searchText = "bitcoin"

        #expect(model.state == .error(.network))
    }
}
