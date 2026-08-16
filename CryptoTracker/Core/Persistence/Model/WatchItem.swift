//
//  WatchItem.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftData

/// One starred coin, as stored on disk.
///
/// Deliberately thin: an identifier and two pieces of bookkeeping. Everything else about a
/// coin — its name, price, market cap — belongs to the market catalogue and the live
/// stream, and duplicating any of it here would mean a watchlist that goes stale the
/// moment the seed changes.
///
/// This type never leaves the data layer. `WatchlistRepository` maps it to the `Watchlist`
/// domain value, so nothing above ever holds a `@Model` object whose `ModelContext` might
/// outlive it.
@Model
final class WatchItem {
    /// The coin's identifier, e.g. `"bitcoin"`.
    ///
    /// Unique so the store itself refuses a duplicate. The repository also checks before
    /// inserting — the attribute is a backstop, not the logic, because a constraint
    /// violation surfaces as a save failure rather than as something a caller can reason
    /// about.
    @Attribute(.unique) var coinID: String

    /// When the user starred it. Not currently displayed; kept because "recently added"
    /// is the first sort anyone asks for.
    var addedAt: Date

    /// Position in the user's own ordering, maintained by drag-to-reorder.
    var sortIndex: Int

    init(coinID: String, addedAt: Date = .now, sortIndex: Int = 0) {
        self.coinID = coinID
        self.addedAt = addedAt
        self.sortIndex = sortIndex
    }
}
