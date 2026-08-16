//
//  SwiftDataPortfolioRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import SwiftData

/// The SwiftData-backed portfolio.
///
/// Mirrors `SwiftDataWatchlistRepository`: `@Model` objects never leave this file, the
/// container is held alongside the context, and every mutation republishes.
@MainActor
final class SwiftDataPortfolioRepository: PortfolioRepository {

    /// **Required.** A `ModelContext` does not retain its `ModelContainer`; holding only
    /// the context leaves the container to deallocate, after which the context dangles and
    /// the next fetch traps inside SwiftData with no error message.
    private let container: ModelContainer
    private let context: ModelContext
    private let subject: CurrentValueSubject<[Holding], Never>

    init(container: ModelContainer) {
        self.container = container
        self.context = container.mainContext
        self.subject = CurrentValueSubject([])
        refresh()
    }

    // MARK: - Reading

    var holdings: AnyPublisher<[Holding], Never> { subject.eraseToAnyPublisher() }

    var current: [Holding] { subject.value }

    // MARK: - Writing

    func add(_ holding: Holding) throws {
        context.insert(
            HoldingRecord(
                id: holding.id,
                coinID: holding.coinID,
                amount: holding.amount,
                buyPrice: holding.buyPrice,
                addedAt: holding.addedAt
            )
        )
        try commit()
    }

    func update(_ holding: Holding) throws {
        // Silently ignoring an unknown id is deliberate: an edit sheet left open while the
        // holding was deleted elsewhere should not put it back.
        guard let record = try record(for: holding.id) else { return }
        record.coinID = holding.coinID
        record.amount = holding.amount
        record.buyPrice = holding.buyPrice
        try commit()
    }

    func remove(id: UUID) throws {
        guard let record = try record(for: id) else { return }
        context.delete(record)
        try commit()
    }

    // MARK: - Store access

    private func records() throws -> [HoldingRecord] {
        let descriptor = FetchDescriptor<HoldingRecord>(
            sortBy: [SortDescriptor(\.addedAt, order: .forward)]
        )
        do {
            return try context.fetch(descriptor)
        } catch {
            throw AppError.persistence("Could not read your holdings: \(error.localizedDescription)")
        }
    }

    private func record(for id: UUID) throws -> HoldingRecord? {
        var descriptor = FetchDescriptor<HoldingRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        do {
            return try context.fetch(descriptor).first
        } catch {
            throw AppError.persistence("Could not read your holdings: \(error.localizedDescription)")
        }
    }

    private func commit() throws {
        do {
            try context.save()
        } catch {
            throw AppError.persistence("Could not save your holdings: \(error.localizedDescription)")
        }
        refresh()
    }

    private func refresh() {
        let holdings = (try? records())?.map {
            Holding(
                id: $0.id,
                coinID: $0.coinID,
                amount: $0.amount,
                buyPrice: $0.buyPrice,
                addedAt: $0.addedAt
            )
        } ?? []
        subject.send(holdings)
    }
}
