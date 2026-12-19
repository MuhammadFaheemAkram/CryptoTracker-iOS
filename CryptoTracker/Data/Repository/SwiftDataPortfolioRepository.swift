//
//  SwiftDataPortfolioRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import SwiftData

/// The ledger in SwiftData (Phase 7A), with each row's place in the sync.
///
/// Two audiences, two halves:
/// - the screens (`PortfolioRepository`): save and delete, which mark rows pending and return at once;
/// - the sync (`TransactionSyncStore`): read the pending rows, store the server's answers, replace the
///   confirmed rows with the server's copy.
@MainActor
final class SwiftDataPortfolioRepository: PortfolioRepository, TransactionSyncStore {
    /// **Required.** A `ModelContext` does not retain its `ModelContainer`; holding only
    /// the context leaves the container to deallocate, after which the context dangles and
    /// the next fetch traps inside SwiftData with no error message.
    private let container: ModelContainer
    private let context: ModelContext
    private let subject: CurrentValueSubject<[Transaction], Never>
    private let now: () -> Date

    /// Called after every change the PERSON made (not the sync's own writes): the composition root points it
    /// at `SyncEngine.requestSync()`.
    var onLocalChange: (() -> Void)?

    init(container: ModelContainer, now: @escaping () -> Date = Date.init) {
        self.container = container
        self.context = container.mainContext
        self.subject = CurrentValueSubject([])
        self.now = now
        refresh()
    }

    // MARK: - Reading

    var transactions: AnyPublisher<[Transaction], Never> { subject.eraseToAnyPublisher() }
    var current: [Transaction] { subject.value }

    // MARK: - Writing (the person)

    func save(_ transaction: Transaction) throws {
        if let record = try record(for: transaction.id) {
            apply(transaction, to: record)
            // Never sent: still a create, with the new content. On the server: an update.
            if record.syncState != .pendingCreate { record.syncState = .pendingUpdate }
            record.changedAt = now()
        } else {
            context.insert(makeRecord(transaction, state: .pendingCreate))
        }
        try commit()
        onLocalChange?()
    }

    func delete(id: UUID) throws {
        guard let record = try record(for: id) else { return }
        if record.syncState == .pendingCreate {
            // The server never had it: just forget it.
            context.delete(record)
        } else {
            // Hidden now, deleted on the server by the next sync.
            record.syncState = .pendingDelete
            record.changedAt = now()
        }
        try commit()
        onLocalChange?()
    }

    // MARK: - TransactionSyncStore (the sync)

    func pendingRecords() throws -> [TransactionSnapshot] {
        try records().filter { $0.syncState != .synced }.map(TransactionSnapshot.init)
    }

    func pendingCount() -> Int {
        ((try? records()) ?? []).filter { $0.syncState != .synced }.count
    }

    func snapshot(id: UUID) throws -> TransactionSnapshot? {
        try record(for: id).map(TransactionSnapshot.init)
    }

    func storeServerCopy(_ transaction: Transaction) throws {
        if let record = try record(for: transaction.id) {
            apply(transaction, to: record)
            record.syncState = .synced
            record.changedAt = now()
        } else {
            context.insert(makeRecord(transaction, state: .synced))
        }
        try commit()
    }

    func setState(id: UUID, _ state: SyncState) throws {
        guard let record = try record(for: id) else { return }
        record.syncState = state
        try commit()
    }

    func remove(id: UUID) throws {
        guard let record = try record(for: id) else { return }
        context.delete(record)
        try commit()
    }

    /// The pull: every confirmed row becomes the server's copy (rows deleted elsewhere disappear, rows added
    /// elsewhere appear), but a row still pending here is left alone: the next sync sends it.
    func replaceSynced(with server: [Transaction]) throws {
        let all = try records()
        let pendingIDs = Set(all.filter { $0.syncState != .synced }.map(\.id))
        for record in all where record.syncState == .synced {
            context.delete(record)
        }
        let stamp = now()
        for transaction in server where !pendingIDs.contains(transaction.id) {
            let record = makeRecord(transaction, state: .synced)
            record.changedAt = stamp
            context.insert(record)
        }
        try commit()
    }

    func clear() throws {
        for record in try records() {
            context.delete(record)
        }
        try commit()
    }

    /// Every distinct rate day in the ledger, for `FxRepository` to make sure it has each one.
    func rateDays() -> Set<String> {
        Set(((try? records()) ?? []).map { $0.rateDay ?? PortfolioCalculator.utcDay($0.executedAt) })
    }

    // MARK: - Store access

    private func records() throws -> [TransactionRecord] {
        let descriptor = FetchDescriptor<TransactionRecord>(
            sortBy: [SortDescriptor(\.executedAt, order: .reverse)]
        )
        do {
            return try context.fetch(descriptor)
        } catch {
            throw AppError.persistence("Could not read your transactions: \(error.localizedDescription)")
        }
    }

    private func record(for id: UUID) throws -> TransactionRecord? {
        var descriptor = FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        do {
            return try context.fetch(descriptor).first
        } catch {
            throw AppError.persistence("Could not read your transactions: \(error.localizedDescription)")
        }
    }

    private func makeRecord(_ transaction: Transaction, state: SyncState) -> TransactionRecord {
        TransactionRecord(
            id: transaction.id,
            coinID: transaction.coinID,
            type: transaction.type.rawValue,
            amount: transaction.amount,
            price: transaction.price,
            fee: transaction.fee,
            currency: transaction.currency.code,
            executedAt: transaction.executedAt,
            note: transaction.note,
            usdRate: transaction.usdRate,
            rateDay: transaction.rateDay,
            syncState: state,
            changedAt: now()
        )
    }

    private func apply(_ transaction: Transaction, to record: TransactionRecord) {
        // The type and the coin can't change (the API refuses it too): an edit is amount, price, fee,
        // currency, time and note.
        record.amount = transaction.amount
        record.price = transaction.price
        record.fee = transaction.fee
        record.currency = transaction.currency.code
        record.executedAt = transaction.executedAt
        record.note = transaction.note
        record.usdRate = transaction.usdRate
        record.rateDay = transaction.rateDay
    }

    private func commit() throws {
        do {
            try context.save()
        } catch {
            throw AppError.persistence("Could not save your transactions: \(error.localizedDescription)")
        }
        refresh()
    }

    private func refresh() {
        let visible = ((try? records()) ?? [])
            .filter { $0.syncState != .pendingDelete }
            .map { TransactionSnapshot($0).transaction }
        subject.send(visible)
    }
}

/// A stored row with its sync bookkeeping: what the sync engine works with (a value, so it can be held across
/// an `await` without touching SwiftData).
nonisolated struct TransactionSnapshot: Sendable, Equatable {
    let transaction: Transaction
    let syncState: SyncState
    let changedAt: Date

    var id: UUID { transaction.id }
}

extension TransactionSnapshot {
    @MainActor
    init(_ record: TransactionRecord) {
        let syncState = record.syncState
        self.init(
            transaction: Transaction(
                id: record.id,
                coinID: record.coinID,
                type: .from(apiName: record.type),
                amount: record.amount,
                price: record.price,
                fee: record.fee,
                currency: Currency.from(code: record.currency) ?? .usd,
                executedAt: record.executedAt,
                note: record.note,
                usdRate: record.usdRate,
                rateDay: record.rateDay,
                isPending: syncState != .synced
            ),
            syncState: syncState,
            changedAt: record.changedAt
        )
    }
}

/// What `SyncEngine` needs from the ledger's store. A protocol so the engine's tests could swap the store,
/// though they use the real one on an in-memory container (the merge rules live here, worth testing too).
@MainActor
protocol TransactionSyncStore: AnyObject {
    func pendingRecords() throws -> [TransactionSnapshot]
    func pendingCount() -> Int
    func snapshot(id: UUID) throws -> TransactionSnapshot?
    func storeServerCopy(_ transaction: Transaction) throws
    func setState(id: UUID, _ state: SyncState) throws
    func remove(id: UUID) throws
    func replaceSynced(with server: [Transaction]) throws
    func clear() throws
}
