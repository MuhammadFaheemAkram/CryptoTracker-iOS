//
//  PortfolioStoreTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import SwiftData
import Testing
@testable import CryptoTracker

/// Holdings against a real store, one fresh in-memory container per test.
///
/// The container is returned alongside the repository and held for the length of the test:
/// a `ModelContext` does not retain its `ModelContainer`.
@Suite("SwiftData portfolio", .serialized)
@MainActor
struct SwiftDataPortfolioRepositoryTests {

    private func makeRepository() throws -> (SwiftDataPortfolioRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        return (SwiftDataPortfolioRepository(container: container), container)
    }

    @Test("A fresh store has no holdings")
    func startsEmpty() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        #expect(repository.current.isEmpty)
    }

    @Test("Adding stores the amount and price exactly")
    func addStoresValues() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        try repository.add(
            Holding(
                coinID: "bitcoin",
                amount: Decimal(string: "0.4215")!,
                buyPrice: Decimal(string: "30000.55")!
            )
        )

        let holding = try #require(repository.current.first)
        #expect(holding.coinID == "bitcoin")
        #expect(holding.amount == Decimal(string: "0.4215")!)
        #expect(holding.buyPrice == Decimal(string: "30000.55")!)
    }

    @Test("Two holdings of the same coin are both kept")
    func duplicateCoinsAreAllowed() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        // Separate purchases are separate facts; the portfolio aggregates them for the
        // chart, not for the store.
        try repository.add(Holding(coinID: "bitcoin", amount: 1, buyPrice: 20_000))
        try repository.add(Holding(coinID: "bitcoin", amount: 2, buyPrice: 60_000))

        #expect(repository.current.count == 2)
    }

    @Test("Updating replaces the values but keeps the identity")
    func updateKeepsIdentity() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        let original = Holding(coinID: "bitcoin", amount: 1, buyPrice: 100)
        try repository.add(original)

        var edited = original
        edited.amount = 3
        edited.buyPrice = 250
        try repository.update(edited)

        #expect(repository.current.count == 1)
        let stored = try #require(repository.current.first)
        #expect(stored.id == original.id)
        #expect(stored.amount == 3)
        #expect(stored.buyPrice == 250)
    }

    @Test("Updating an unknown id does nothing, rather than resurrecting it")
    func updateUnknownIsIgnored() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        // An edit sheet left open while the holding was deleted elsewhere must not put it
        // back on save.
        try repository.update(Holding(coinID: "bitcoin", amount: 1, buyPrice: 100))

        #expect(repository.current.isEmpty)
    }

    @Test("Removing deletes exactly one holding")
    func removeDeletesOne() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        let first = Holding(coinID: "bitcoin", amount: 1, buyPrice: 100)
        let second = Holding(coinID: "solana", amount: 5, buyPrice: 20)
        try repository.add(first)
        try repository.add(second)

        try repository.remove(id: first.id)

        #expect(repository.current.map(\.coinID) == ["solana"])
    }

    @Test("Removing an unknown id is a no-op")
    func removeUnknownIsIgnored() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        try repository.add(Holding(coinID: "bitcoin", amount: 1, buyPrice: 100))
        try repository.remove(id: UUID())

        #expect(repository.current.count == 1)
    }

    @Test("Holdings persist and keep their order")
    func holdingsPersist() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let repository = SwiftDataPortfolioRepository(container: container)

        try repository.add(Holding(coinID: "bitcoin", amount: 1, buyPrice: 100,
                                   addedAt: Date(timeIntervalSince1970: 100)))
        try repository.add(Holding(coinID: "solana", amount: 2, buyPrice: 20,
                                   addedAt: Date(timeIntervalSince1970: 200)))

        let reopened = SwiftDataPortfolioRepository(container: container)
        #expect(reopened.current.map(\.coinID) == ["bitcoin", "solana"])
    }

    @Test("The publisher replays and emits on every change")
    func publisherEmits() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        let probe = PublisherProbe(repository.holdings)
        #expect(probe.count == 1)

        let holding = Holding(coinID: "bitcoin", amount: 1, buyPrice: 100)
        try repository.add(holding)
        try repository.remove(id: holding.id)

        #expect(probe.count == 3)
        #expect(probe.last?.isEmpty == true)
    }

    @Test("The watchlist and portfolio share a container without colliding")
    func modelsCoexist() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let watchlist = SwiftDataWatchlistRepository(container: container)
        let portfolio = SwiftDataPortfolioRepository(container: container)

        try watchlist.toggle("bitcoin")
        try portfolio.add(Holding(coinID: "solana", amount: 1, buyPrice: 1))

        #expect(watchlist.current.coinIDs == ["bitcoin"])
        #expect(portfolio.current.map(\.coinID) == ["solana"])
    }
}

@Suite("Portfolio use cases", .serialized)
@MainActor
struct PortfolioUseCaseTests {

    private func makeUseCases() throws -> (AddHoldingUseCase, UpdateHoldingUseCase, SwiftDataPortfolioRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let repository = SwiftDataPortfolioRepository(container: container)
        return (
            AddHoldingUseCase(repository: repository),
            UpdateHoldingUseCase(repository: repository),
            repository,
            container
        )
    }

    @Test("A zero or negative amount is rejected at the boundary, not just in the form")
    func rejectsNonPositiveAmounts() throws {
        let (add, _, repository, container) = try makeUseCases()
        defer { _ = container }

        #expect(throws: AppError.self) {
            try add.execute(Holding(coinID: "bitcoin", amount: 0, buyPrice: 100))
        }
        #expect(throws: AppError.self) {
            try add.execute(Holding(coinID: "bitcoin", amount: -1, buyPrice: 100))
        }
        #expect(repository.current.isEmpty)
    }

    @Test("A negative buy price is rejected")
    func rejectsNegativePrice() throws {
        let (add, _, repository, container) = try makeUseCases()
        defer { _ = container }

        #expect(throws: AppError.self) {
            try add.execute(Holding(coinID: "bitcoin", amount: 1, buyPrice: -5))
        }
        #expect(repository.current.isEmpty)
    }

    @Test("A zero buy price is accepted — that is an airdrop")
    func acceptsZeroPrice() throws {
        let (add, _, repository, container) = try makeUseCases()
        defer { _ = container }

        try add.execute(Holding(coinID: "bitcoin", amount: 1, buyPrice: 0))

        #expect(repository.current.count == 1)
    }

    @Test("The same rules apply to an edit")
    func updateValidatesToo() throws {
        let (add, update, repository, container) = try makeUseCases()
        defer { _ = container }

        let holding = Holding(coinID: "bitcoin", amount: 1, buyPrice: 100)
        try add.execute(holding)

        var invalid = holding
        invalid.amount = 0
        #expect(throws: AppError.self) {
            try update.execute(invalid)
        }
        #expect(repository.current.first?.amount == 1)
    }
}
