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

/// The ledger against a real store, one fresh in-memory container per test (Phase 7A: transactions with a
/// sync state, where Phase 4 stored holdings).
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

    @Test("A fresh store has no transactions")
    func startsEmpty() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        #expect(repository.current.isEmpty)
    }

    @Test("Saving stores every field exactly, as a pending create")
    func saveStoresValues() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }

        let transaction = Transaction.fixture(
            type: .sell, amount: Decimal(string: "0.4215")!, price: Decimal(string: "30000.55")!,
            fee: Decimal(string: "1.25")!, currency: .eur, note: "took profit", usdRate: Decimal(string: "0.92421")!, rateDay: "2026-12-11"
        )
        try repository.save(transaction)

        let stored = try #require(repository.current.first)
        #expect(stored.type == .sell)
        #expect(stored.amount == Decimal(string: "0.4215")!)
        #expect(stored.price == Decimal(string: "30000.55")!)
        #expect(stored.fee == Decimal(string: "1.25")!)
        #expect(stored.currency == .eur)
        #expect(stored.note == "took profit")
        #expect(stored.usdRate == Decimal(string: "0.92421")!)
        #expect(stored.isPending)
        #expect(try repository.pendingRecords().first?.syncState == .pendingCreate)
    }

    @Test("Editing a never-sent transaction keeps it a create")
    func editOfCreateStaysCreate() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        var transaction = Transaction.fixture()
        try repository.save(transaction)

        transaction.amount = 2
        try repository.save(transaction)

        #expect(try repository.pendingRecords().map(\.syncState) == [.pendingCreate])
        #expect(repository.current.first?.amount == 2)
    }

    @Test("Editing a synced transaction makes it an update")
    func editOfSyncedIsUpdate() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        var transaction = Transaction.fixture()
        try repository.storeServerCopy(transaction)

        transaction.price = 200
        try repository.save(transaction)

        #expect(try repository.pendingRecords().map(\.syncState) == [.pendingUpdate])
    }

    @Test("Deleting a never-sent transaction forgets it; deleting a synced one hides it until sent")
    func deleteDependsOnState() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        let local = Transaction.fixture(coinID: "bitcoin")
        let synced = Transaction.fixture(coinID: "solana")
        try repository.save(local)
        try repository.storeServerCopy(synced)

        try repository.delete(id: local.id)
        try repository.delete(id: synced.id)

        #expect(repository.current.isEmpty)
        #expect(try repository.pendingRecords().map(\.id) == [synced.id])
        #expect(try repository.pendingRecords().first?.syncState == .pendingDelete)
    }

    @Test("Deleting an unknown id is a no-op")
    func deleteUnknownIsNoOp() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        try repository.save(.fixture())

        try repository.delete(id: UUID())

        #expect(repository.current.count == 1)
    }

    @Test("The pull replaces confirmed rows but leaves pending ones alone")
    func replaceSyncedKeepsPending() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        let deletedElsewhere = Transaction.fixture(coinID: "aptos")
        var editedHere = Transaction.fixture(coinID: "bitcoin")
        try repository.storeServerCopy(deletedElsewhere)
        try repository.storeServerCopy(editedHere)
        editedHere.amount = 5
        try repository.save(editedHere)
        let newHere = Transaction.fixture(coinID: "solana")
        try repository.save(newHere)

        let addedElsewhere = Transaction.fixture(coinID: "ethereum")
        var serverEdited = editedHere
        serverEdited.amount = 1
        try repository.replaceSynced(with: [serverEdited, addedElsewhere])

        let byCoin = Dictionary(uniqueKeysWithValues: repository.current.map { ($0.coinID, $0) })
        #expect(Set(byCoin.keys) == ["bitcoin", "solana", "ethereum"])
        #expect(byCoin["bitcoin"]?.amount == 5) // the local edit waits to be sent
        #expect(byCoin["ethereum"]?.isPending == false)
    }

    @Test("Every change the person makes asks for a sync; the sync's own writes don't")
    func onlyPersonChangesTriggerSync() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        var requests = 0
        repository.onLocalChange = { requests += 1 }

        let transaction = Transaction.fixture()
        try repository.save(transaction)
        try repository.delete(id: transaction.id)
        try repository.storeServerCopy(.fixture())
        try repository.replaceSynced(with: [])

        #expect(requests == 2)
    }

    @Test("Transactions persist newest first")
    func newestFirst() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        try repository.save(.fixture(coinID: "old", executedAt: Date(timeIntervalSince1970: 1)))
        try repository.save(.fixture(coinID: "new", executedAt: Date(timeIntervalSince1970: 2)))

        #expect(repository.current.map(\.coinID) == ["new", "old"])
    }

    @Test("The publisher replays and emits on every change")
    func publisherEmits() throws {
        let (repository, container) = try makeRepository()
        defer { _ = container }
        let probe = PublisherProbe(repository.transactions)
        let transaction = Transaction.fixture()

        try repository.save(transaction)
        try repository.delete(id: transaction.id)

        #expect(probe.count == 3)
        #expect(probe.last?.isEmpty == true)
    }

    @Test("The watchlist and portfolio share a container without colliding")
    func modelsCoexist() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let watchlist = SwiftDataWatchlistRepository(container: container)
        let portfolio = SwiftDataPortfolioRepository(container: container)

        try watchlist.toggle("bitcoin")
        try portfolio.save(.fixture(coinID: "solana"))

        #expect(watchlist.current.coinIDs == ["bitcoin"])
        #expect(portfolio.current.map(\.coinID) == ["solana"])
    }
}

@Suite("Holdings become transactions", .serialized)
@MainActor
struct LegacyHoldingsMigrationTests {

    @Test("Each holding becomes a USD purchase with its own id, and the holdings are emptied")
    func holdingsBecomeBuys() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let id = UUID()
        let date = Date(timeIntervalSince1970: 1_765_000_000)
        context.insert(HoldingRecord(id: id, coinID: "bitcoin", amount: Decimal(string: "0.5")!, buyPrice: 58_000, addedAt: date))
        try context.save()

        let moved = try LegacyHoldingsMigration.run(in: context)

        #expect(moved == 1)
        #expect(try context.fetch(FetchDescriptor<HoldingRecord>()).isEmpty)
        let repository = SwiftDataPortfolioRepository(container: container)
        let transaction = try #require(repository.current.first)
        #expect(transaction.id == id)
        #expect(transaction.type == .buy)
        #expect(transaction.amount == Decimal(string: "0.5")!)
        #expect(transaction.price == 58_000)
        // Before 7A the typed numbers were dollars, whatever symbol was on the screen.
        #expect(transaction.currency == .usd)
        #expect(transaction.executedAt == date)
        #expect(try repository.pendingRecords().first?.syncState == .pendingCreate)
    }

    @Test("Running twice moves nothing the second time")
    func idempotent() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(HoldingRecord(coinID: "bitcoin", amount: 1, buyPrice: 1))
        try context.save()

        try LegacyHoldingsMigration.run(in: context)
        #expect(try LegacyHoldingsMigration.run(in: context) == 0)
        #expect(try context.fetch(FetchDescriptor<TransactionRecord>()).count == 1)
    }

    @Test("A holding already moved (the app killed halfway) isn't duplicated")
    func noDuplicateAfterCrash() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let id = UUID()
        context.insert(HoldingRecord(id: id, coinID: "bitcoin", amount: 1, buyPrice: 1))
        try context.save()
        SwiftDataPortfolioRepository(container: container).onLocalChange = nil
        try SwiftDataPortfolioRepository(container: container).save(.fixture(id: id, coinID: "bitcoin"))

        try LegacyHoldingsMigration.run(in: context)

        #expect(try context.fetch(FetchDescriptor<TransactionRecord>()).count == 1)
    }
}

@Suite("Portfolio use cases", .serialized)
@MainActor
struct PortfolioUseCaseTests {

    private func makeUseCases() throws -> (SaveTransactionUseCase, DeleteTransactionUseCase, SwiftDataPortfolioRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let repository = SwiftDataPortfolioRepository(container: container)
        return (SaveTransactionUseCase(repository: repository), DeleteTransactionUseCase(repository: repository), repository, container)
    }

    @Test("A zero or negative amount is rejected at the boundary, not just in the form")
    func rejectsNonPositiveAmounts() throws {
        let (save, _, repository, container) = try makeUseCases()
        defer { _ = container }

        #expect(throws: AppError.self) { try save.execute(.fixture(amount: 0)) }
        #expect(throws: AppError.self) { try save.execute(.fixture(amount: -1)) }
        #expect(repository.current.isEmpty)
    }

    @Test("A negative price or fee is rejected")
    func rejectsNegativeMoney() throws {
        let (save, _, repository, container) = try makeUseCases()
        defer { _ = container }

        #expect(throws: AppError.self) { try save.execute(.fixture(price: -5)) }
        #expect(throws: AppError.self) { try save.execute(.fixture(fee: -1)) }
        #expect(repository.current.isEmpty)
    }

    @Test("A zero price is accepted — that is an airdrop")
    func acceptsZeroPrice() throws {
        let (save, _, repository, container) = try makeUseCases()
        defer { _ = container }

        try save.execute(.fixture(type: .transferIn, price: 0))

        #expect(repository.current.count == 1)
    }

    @Test("Selling more than was held at that moment is refused")
    func oversellRefused() throws {
        let (save, _, repository, container) = try makeUseCases()
        defer { _ = container }
        try save.execute(.fixture(amount: 1, executedAt: Date(timeIntervalSince1970: 10)))

        // More than held, and a sale back-dated before the purchase.
        #expect(throws: AppError.self) { try save.execute(.fixture(type: .sell, amount: 2, executedAt: Date(timeIntervalSince1970: 20))) }
        #expect(throws: AppError.self) { try save.execute(.fixture(type: .sell, amount: 1, executedAt: Date(timeIntervalSince1970: 5))) }
        #expect(repository.current.count == 1)
    }

    @Test("Deleting a purchase a later sale needed is refused")
    func deleteNeededBuyRefused() throws {
        let (save, delete, repository, container) = try makeUseCases()
        defer { _ = container }
        let buy = Transaction.fixture(amount: 1, executedAt: Date(timeIntervalSince1970: 10))
        let sell = Transaction.fixture(type: .sell, amount: 1, executedAt: Date(timeIntervalSince1970: 20))
        try save.execute(buy)
        try save.execute(sell)

        #expect(throws: AppError.self) { try delete.execute(id: buy.id) }
        try delete.execute(id: sell.id)
        try delete.execute(id: buy.id)
        #expect(repository.current.isEmpty)
    }
}
