//
//  SwiftDataWatchlistRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import SwiftData

/// The SwiftData-backed watchlist.
///
/// `@Model` objects never leave this file. Callers receive a `Watchlist` value, which
/// cannot dangle when a context goes away and carries no lazy faults that would fire on a
/// thread the store does not expect.
///
/// ### Publishing changes
///
/// SwiftData has no publisher of its own, so this repository republishes after each
/// mutation it performs. That is sound here because it is the **only writer** — the store
/// is not shared with an extension, a background sync, or a second context. An app with
/// more than one writer would have to observe the store instead of assuming it, and this
/// is the file that would change.
@MainActor
final class SwiftDataWatchlistRepository: WatchlistRepository {

    /// **Required.** A `ModelContext` does not retain its `ModelContainer`: `mainContext`
    /// is owned *by* the container, so a type holding only the context leaves the container
    /// unreferenced. It deallocates, the context dangles, and the next fetch traps inside
    /// SwiftData with no error message. The app usually survives by accident because the
    /// composition root holds the container; a test that builds one as a local does not.
    /// (See `docs/TESTING.md`.)
    private let container: ModelContainer
    private let context: ModelContext
    private let subject: CurrentValueSubject<Watchlist, Never>

    init(container: ModelContainer) {
        self.container = container
        self.context = container.mainContext
        self.subject = CurrentValueSubject(.empty)
        refresh()
    }

    // MARK: - Reading

    var watchlist: AnyPublisher<Watchlist, Never> { subject.eraseToAnyPublisher() }

    var current: Watchlist { subject.value }

    // MARK: - Writing

    func toggle(_ coinID: String) throws {
        if let existing = try item(for: coinID) {
            context.delete(existing)
        } else {
            context.insert(WatchItem(coinID: coinID, sortIndex: try nextSortIndex()))
        }
        try commit()
    }

    func remove(_ coinID: String) throws {
        guard let existing = try item(for: coinID) else { return }
        context.delete(existing)
        try commit()
    }

    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) throws {
        let ordered = try items().reordered(fromOffsets: offsets, toOffset: destination)

        // Rewrite every index rather than patching the moved range: renumbering from zero
        // is cheap at this size and leaves no gaps for a later insert to collide with.
        for (index, item) in ordered.enumerated() {
            item.sortIndex = index
        }
        try commit()
    }

    // MARK: - Store access

    private func items() throws -> [WatchItem] {
        let descriptor = FetchDescriptor<WatchItem>(
            sortBy: [SortDescriptor(\.sortIndex, order: .forward)]
        )
        do {
            return try context.fetch(descriptor)
        } catch {
            throw AppError.persistence("Could not read the watchlist: \(error.localizedDescription)")
        }
    }

    private func item(for coinID: String) throws -> WatchItem? {
        // Predicate rather than fetch-all-and-filter: the store can use its index, and the
        // comparison is exact — identifiers are opaque tokens, not user-facing text, so
        // there is no case folding to think about here.
        var descriptor = FetchDescriptor<WatchItem>(
            predicate: #Predicate { $0.coinID == coinID }
        )
        descriptor.fetchLimit = 1
        do {
            return try context.fetch(descriptor).first
        } catch {
            throw AppError.persistence("Could not read the watchlist: \(error.localizedDescription)")
        }
    }

    private func nextSortIndex() throws -> Int {
        (try items().map(\.sortIndex).max() ?? -1) + 1
    }

    /// Saves, then republishes. Both, always — a save nobody hears about is a UI that
    /// silently disagrees with the store.
    private func commit() throws {
        do {
            try context.save()
        } catch {
            throw AppError.persistence("Could not save the watchlist: \(error.localizedDescription)")
        }
        refresh()
    }

    private func refresh() {
        let ids = (try? items())?.map(\.coinID) ?? []
        subject.send(Watchlist(coinIDs: ids))
    }
}
