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
final class SwiftDataWatchlistRepository: WatchlistRepository, WatchlistSyncStore {
    /// **Required.** A `ModelContext` does not retain its `ModelContainer`: `mainContext`
    /// is owned *by* the container, so a type holding only the context leaves the container
    /// unreferenced. It deallocates, the context dangles, and the next fetch traps inside
    /// SwiftData with no error message. The app usually survives by accident because the
    /// composition root holds the container; a test that builds one as a local does not.
    /// (See `docs/TESTING.md`.)
    private let container: ModelContainer
    private let context: ModelContext
    private let subject: CurrentValueSubject<Watchlist, Never>
    private let now: () -> Date

    /// Phase 7A: called after every change the PERSON made; the composition root points it at the sync.
    var onLocalChange: (() -> Void)?

    init(container: ModelContainer, now: @escaping () -> Date = Date.init) {
        self.container = container
        self.context = container.mainContext
        self.subject = CurrentValueSubject(.empty)
        self.now = now
        refresh()
    }

    // MARK: - Reading

    var watchlist: AnyPublisher<Watchlist, Never> { subject.eraseToAnyPublisher() }
    var current: Watchlist { subject.value }

    // MARK: - Writing (the person)

    func toggle(_ coinID: String) throws {
        if let existing = try item(for: coinID) {
            switch existing.syncState {
            case .pendingRemove:
                // Unstarred and starred again before the sync ran: the server never heard about the unstar,
                // so the star simply stays, in the place the server still has it.
                existing.syncState = .synced
            default:
                unstar(existing)
            }
        } else {
            // New stars go to the END, as this app has always added them (and as the server's PUT does).
            context.insert(WatchItem(coinID: coinID, addedAt: now(), sortIndex: try nextSortIndex(), syncState: .pendingAdd))
        }
        try commit()
        onLocalChange?()
    }

    func remove(_ coinID: String) throws {
        guard let existing = try item(for: coinID), existing.syncState != .pendingRemove else { return }
        unstar(existing)
        try commit()
        onLocalChange?()
    }

    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) throws {
        let visible = try items().filter { $0.syncState != .pendingRemove }
        let moved = offsets.filter { visible.indices.contains($0) }.map { visible[$0] }
        let ordered = visible.reordered(fromOffsets: offsets, toOffset: destination)
        // Rewrite every index rather than patching the moved range: renumbering from zero
        // is cheap at this size and leaves no gaps for a later insert to collide with.
        for (index, item) in ordered.enumerated() {
            item.sortIndex = index
        }
        // Phase 7A: the dragged coins are what the server needs to hear about, each as "now after X".
        let stamp = now()
        for item in moved {
            item.movedAt = stamp
        }
        try commit()
        onLocalChange?()
    }

    private func unstar(_ item: WatchItem) {
        if item.syncState == .pendingAdd {
            context.delete(item) // never reached the server: just forget it
        } else {
            item.syncState = .pendingRemove // hidden now, removed on the server by the next sync
            item.movedAt = nil
        }
    }

    // MARK: - WatchlistSyncStore (the sync)

    func pendingItems() throws -> [WatchSnapshot] {
        try items().filter { $0.syncState != .synced || $0.movedAt != nil }.map(WatchSnapshot.init)
    }

    func pendingCount() -> Int {
        ((try? items()) ?? []).filter { $0.syncState != .synced || $0.movedAt != nil }.count
    }

    /// Every star the person sees, in their order: what the first sign-in imports.
    func visibleItems() throws -> [WatchSnapshot] {
        try items().filter { $0.syncState != .pendingRemove }.map(WatchSnapshot.init)
    }

    /// The star shown just before `coinID`, as the phone shows it now; nil when it's first.
    func coinBefore(_ coinID: String) throws -> String? {
        let visible = try items().filter { $0.syncState != .pendingRemove }.map(\.coinID)
        guard let index = visible.firstIndex(of: coinID), index > 0 else { return nil }
        return visible[index - 1]
    }

    func setState(_ coinID: String, _ state: SyncState) throws {
        guard let item = try item(for: coinID) else { return }
        item.syncState = state
        try commit()
    }

    /// Clears a sent drag, unless the person dragged the coin AGAIN while it was on its way.
    func clearMove(_ coinID: String, ifMovedAt sent: Date) throws {
        guard let item = try item(for: coinID), item.movedAt == sent else { return }
        item.movedAt = nil
        try commit()
    }

    func delete(_ coinID: String) throws {
        guard let item = try item(for: coinID) else { return }
        context.delete(item)
        try commit()
    }

    /// The pull: the server's list, in the server's order, becomes the phone's, except what is still pending
    /// here (an unstar waits hidden, a new star stays at the end). The array's order IS the order: there is no
    /// index on the wire, so the phone renumbers from it.
    func replaceSynced(with server: [WatchlistItemDTO]) throws {
        let all = try items()
        var byID = Dictionary(all.map { ($0.coinID, $0) }, uniquingKeysWith: { first, _ in first })
        var index = 0
        for entry in server {
            let addedAt = APIDate.parse(entry.addedAt) ?? now()
            if let row = byID.removeValue(forKey: entry.coinId) {
                if row.syncState == .pendingAdd {
                    row.syncState = .synced // starred on another device too: it's there now
                }
                row.addedAt = addedAt
                row.sortIndex = index
            } else {
                context.insert(WatchItem(coinID: entry.coinId, addedAt: addedAt, sortIndex: index, syncState: .synced))
            }
            index += 1
        }
        // What the server doesn't have: removed elsewhere (synced), already gone (pendingRemove), or not sent
        // yet (pendingAdd, kept at the end in its order).
        for row in byID.values.sorted(by: { $0.sortIndex < $1.sortIndex }) {
            if row.syncState == .pendingAdd {
                row.sortIndex = index
                index += 1
            } else {
                context.delete(row)
            }
        }
        try commit()
    }

    func clear() throws {
        for item in try items() {
            context.delete(item)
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
        let ids = ((try? items()) ?? []).filter { $0.syncState != .pendingRemove }.map(\.coinID)
        subject.send(Watchlist(coinIDs: ids))
    }
}

/// A star with its sync bookkeeping, as a value.
nonisolated struct WatchSnapshot: Sendable, Equatable {
    let coinID: String
    let addedAt: Date
    let syncState: SyncState
    let movedAt: Date?
}

extension WatchSnapshot {
    @MainActor
    init(_ item: WatchItem) {
        self.init(coinID: item.coinID, addedAt: item.addedAt, syncState: item.syncState, movedAt: item.movedAt)
    }
}

/// What `SyncEngine` needs from the watchlist's store.
@MainActor
protocol WatchlistSyncStore: AnyObject {
    func pendingItems() throws -> [WatchSnapshot]
    func pendingCount() -> Int
    func visibleItems() throws -> [WatchSnapshot]
    func coinBefore(_ coinID: String) throws -> String?
    func setState(_ coinID: String, _ state: SyncState) throws
    func clearMove(_ coinID: String, ifMovedAt sent: Date) throws
    func delete(_ coinID: String) throws
    func replaceSynced(with server: [WatchlistItemDTO]) throws
    func clear() throws
}
