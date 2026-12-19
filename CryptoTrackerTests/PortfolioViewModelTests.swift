//
//  PortfolioViewModelTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftData
import Testing
@testable import CryptoTracker

/// The pipeline the project has been building toward: a stream that never stops joined to
/// state the user owns. These cases drive both inputs and check the portfolio revalues
/// either way.
@Suite("Portfolio view model", .serialized)
@MainActor
struct PortfolioViewModelTests {

    private func makeEnvironment() throws -> (PortfolioViewModel, StubMarketRepository, SwiftDataPortfolioRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        let market = StubMarketRepository()

        let model = PortfolioViewModel(
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeTransactions: ObserveTransactionsUseCase(repository: portfolio),
            observeCurrency: makeCurrencyUseCase(settings: makeTestSettingsStore())
        )
        return (model, market, portfolio, container)
    }

    @Test("Starts empty when nothing is held")
    func startsEmpty() throws {
        let (model, _, _, container) = try makeEnvironment()
        defer { _ = container }

        #expect(model.state == .empty)
    }

    @Test("A purchase produces a valued position")
    func holdingBecomesPosition() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.save(.fixture(coinID: "bitcoin", amount: 2, price: 30_000))

        #expect(await waitUntil { !model.state.valuation.isEmpty })
        let valuation = model.state.valuation
        #expect(valuation.positions.count == 1)
        #expect(valuation.totalValue == Decimal(string: "134481.00")!)
        #expect(valuation.totalCost == 60_000)
    }

    @Test("A price tick revalues the whole portfolio")
    func tickRevalues() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.save(.fixture(coinID: "bitcoin", amount: 2, price: 30_000))
        #expect(await waitUntil { !model.state.valuation.isEmpty })

        market.move("bitcoin", to: Decimal(string: "70000")!)

        #expect(await waitUntil { model.state.valuation.totalValue == 140_000 })
        #expect(model.state.valuation.totalProfit == 80_000)
        #expect(model.state.valuation.positions.first?.direction == .up)
    }

    @Test("Editing a transaction revalues without a price change")
    func editRevalues() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        let holding = Transaction.fixture(coinID: "bitcoin", amount: 1, price: 30_000)
        try portfolio.save(holding)
        #expect(await waitUntil { !model.state.valuation.isEmpty })

        var doubled = holding
        doubled.amount = 2
        try portfolio.save(doubled)

        #expect(await waitUntil { model.state.valuation.totalValue == Decimal(string: "134481.00")! })
    }

    @Test("Deleting the last transaction returns the screen to its empty state")
    func removingLastEmpties() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        let holding = Transaction.fixture(coinID: "bitcoin", amount: 1, price: 100)
        try portfolio.save(holding)
        #expect(await waitUntil { !model.state.valuation.isEmpty })

        try portfolio.delete(id: holding.id)

        #expect(await waitUntil { model.state == .empty })
    }

    @Test("The header and the rows come out of the same valuation")
    func headerAgreesWithRows() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.save(.fixture(coinID: "bitcoin", amount: 1, price: 1))
        try portfolio.save(.fixture(coinID: "solana", amount: 10, price: 1))
        #expect(await waitUntil { model.state.valuation.positions.count == 2 })

        let valuation = model.state.valuation
        let summed = valuation.positions.reduce(Decimal.zero) { $0 + $1.currentValue }

        // Not a tautology worth skipping: the classic portfolio bug is a header updated in
        // one place and rows in another.
        #expect(valuation.totalValue == summed)
    }

    @Test("Positions are ordered by value, biggest first")
    func positionsOrderedByValue() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.save(.fixture(coinID: "aptos", amount: 1, price: 1))       // ~$8
        try portfolio.save(.fixture(coinID: "bitcoin", amount: 1, price: 1))     // ~$67k
        try portfolio.save(.fixture(coinID: "solana", amount: 1, price: 1))      // ~$149

        #expect(await waitUntil { model.state.valuation.positions.count == 3 })
        #expect(model.state.valuation.positions.map(\.coin.id) == ["bitcoin", "solana", "aptos"])
    }

    @Test("A tick can reorder the rows, and the totals follow")
    func tickCanReorder() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.save(.fixture(coinID: "solana", amount: 1, price: 1))
        try portfolio.save(.fixture(coinID: "aptos", amount: 1, price: 1))
        #expect(await waitUntil { model.state.valuation.positions.count == 2 })
        #expect(model.state.valuation.positions.first?.coin.id == "solana")

        // Aptos moons past Solana.
        market.move("aptos", to: Decimal(string: "500")!)

        #expect(await waitUntil { model.state.valuation.positions.first?.coin.id == "aptos" })
    }

    @Test("Allocation slices track the live values")
    func allocationTracksValues() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.save(.fixture(coinID: "bitcoin", amount: 1, price: 1))
        try portfolio.save(.fixture(coinID: "solana", amount: 1, price: 1))
        #expect(await waitUntil { model.state.valuation.positions.count == 2 })

        let slices = model.state.valuation.allocationSlices()
        #expect(slices.map(\.label) == ["BTC", "SOL"])
        #expect(abs(slices.reduce(0.0) { $0 + $1.percentage } - 100) < 0.001)
    }

    @Test("Changing the currency converts the valuation at today's rate")
    func currencyChangeConverts() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        let market = StubMarketRepository()
        let settings = makeTestSettingsStore()

        let model = PortfolioViewModel(
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeTransactions: ObserveTransactionsUseCase(repository: portfolio),
            observeCurrency: makeCurrencyUseCase(settings: settings)
        )

        _ = try await market.loadSeed()
        try portfolio.save(.fixture(coinID: "bitcoin", amount: 1, price: 1))
        #expect(await waitUntil { !model.state.valuation.isEmpty })
        let before = model.state.valuation.totalValue

        settings.setCurrency(.gbp)

        #expect(await waitUntil { model.currency.currency == .gbp })
        // Phase 7A: really converted (1 USD = 0.8 GBP in the stub rates), not the dollar figure relabelled.
        #expect(model.state.valuation.totalValue == before * Decimal(string: "0.8")!)
        #expect(model.state.valuation.currency.code == "GBP")
    }

    @Test("A chosen currency without a rate yet shows dollars and says so")
    func missingRateFallsBack() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        let market = StubMarketRepository()
        let model = PortfolioViewModel(
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeTransactions: ObserveTransactionsUseCase(repository: portfolio),
            observeCurrency: makeCurrencyUseCase(settings: makeTestSettingsStore(currency: .eur), fx: StubFxRepository())
        )

        #expect(model.currency.isFallback)
        #expect(model.currency.code == "USD")
    }

    @Test("Pending transactions are counted for the footer")
    func pendingCounted() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }
        _ = try await market.loadSeed()

        try portfolio.save(.fixture(coinID: "bitcoin"))
        try portfolio.storeServerCopy(.fixture(coinID: "solana"))

        #expect(await waitUntil { model.pendingCount == 1 })
    }
}
