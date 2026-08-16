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
            observeHoldings: ObserveHoldingsUseCase(repository: portfolio),
            observeSettings: ObserveSettingsUseCase(repository: makeTestSettingsStore()),
            removeHolding: RemoveHoldingUseCase(repository: portfolio)
        )
        return (model, market, portfolio, container)
    }

    @Test("Starts empty when nothing is held")
    func startsEmpty() throws {
        let (model, _, _, container) = try makeEnvironment()
        defer { _ = container }

        #expect(model.state == .empty)
    }

    @Test("Adding a holding produces a valued position")
    func holdingBecomesPosition() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.add(Holding(coinID: "bitcoin", amount: 2, buyPrice: 30_000))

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
        try portfolio.add(Holding(coinID: "bitcoin", amount: 2, buyPrice: 30_000))
        #expect(await waitUntil { !model.state.valuation.isEmpty })

        market.move("bitcoin", to: Decimal(string: "70000")!)

        #expect(await waitUntil { model.state.valuation.totalValue == 140_000 })
        #expect(model.state.valuation.totalProfit == 80_000)
        #expect(model.state.valuation.positions.first?.direction == .up)
    }

    @Test("Editing a holding revalues without a price change")
    func editRevalues() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        let holding = Holding(coinID: "bitcoin", amount: 1, buyPrice: 30_000)
        try portfolio.add(holding)
        #expect(await waitUntil { !model.state.valuation.isEmpty })

        var doubled = holding
        doubled.amount = 2
        try portfolio.update(doubled)

        #expect(await waitUntil { model.state.valuation.totalValue == Decimal(string: "134481.00")! })
    }

    @Test("Removing the last holding returns the screen to its empty state")
    func removingLastEmpties() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        let holding = Holding(coinID: "bitcoin", amount: 1, buyPrice: 100)
        try portfolio.add(holding)
        #expect(await waitUntil { !model.state.valuation.isEmpty })

        model.remove(id: holding.id)

        #expect(await waitUntil { model.state == .empty })
    }

    @Test("The header and the rows come out of the same valuation")
    func headerAgreesWithRows() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.add(Holding(coinID: "bitcoin", amount: 1, buyPrice: 1))
        try portfolio.add(Holding(coinID: "solana", amount: 10, buyPrice: 1))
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
        try portfolio.add(Holding(coinID: "aptos", amount: 1, buyPrice: 1))       // ~$8
        try portfolio.add(Holding(coinID: "bitcoin", amount: 1, buyPrice: 1))     // ~$67k
        try portfolio.add(Holding(coinID: "solana", amount: 1, buyPrice: 1))      // ~$149

        #expect(await waitUntil { model.state.valuation.positions.count == 3 })
        #expect(model.state.valuation.positions.map(\.coin.id) == ["bitcoin", "solana", "aptos"])
    }

    @Test("A tick can reorder the rows, and the totals follow")
    func tickCanReorder() async throws {
        let (model, market, portfolio, container) = try makeEnvironment()
        defer { _ = container }

        _ = try await market.loadSeed()
        try portfolio.add(Holding(coinID: "solana", amount: 1, buyPrice: 1))
        try portfolio.add(Holding(coinID: "aptos", amount: 1, buyPrice: 1))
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
        try portfolio.add(Holding(coinID: "bitcoin", amount: 1, buyPrice: 1))
        try portfolio.add(Holding(coinID: "solana", amount: 1, buyPrice: 1))
        #expect(await waitUntil { model.state.valuation.positions.count == 2 })

        let slices = model.state.valuation.allocationSlices()
        #expect(slices.map(\.label) == ["BTC", "SOL"])
        #expect(abs(slices.reduce(0.0) { $0 + $1.percentage } - 100) < 0.001)
    }

    @Test("Changing the currency reformats without disturbing the valuation")
    func currencyChangeKeepsValues() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        let market = StubMarketRepository()
        let settings = makeTestSettingsStore()

        let model = PortfolioViewModel(
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeHoldings: ObserveHoldingsUseCase(repository: portfolio),
            observeSettings: ObserveSettingsUseCase(repository: settings),
            removeHolding: RemoveHoldingUseCase(repository: portfolio)
        )

        _ = try await market.loadSeed()
        try portfolio.add(Holding(coinID: "bitcoin", amount: 1, buyPrice: 1))
        #expect(await waitUntil { !model.state.valuation.isEmpty })
        let before = model.state.valuation.totalValue

        settings.setCurrency(.gbp)

        #expect(await waitUntil { model.currency == .gbp })
        // Only the formatting changes; the app holds one price series, not one per fiat.
        #expect(model.state.valuation.totalValue == before)
    }
}
