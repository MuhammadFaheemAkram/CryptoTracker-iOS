//
//  WatchlistRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// The user's starred coins, as the domain layer needs them.
///
/// Reads are a **stream**, not a function call: the market list, the watchlist screen and
/// coin detail all show watch state, and all three must agree the instant a star is
/// tapped. Handing each of them a `fetch()` would mean three copies to keep in sync.
///
/// Writes are synchronous and `throws`. A local store either accepts the change or it does
/// not; there is nothing to await.
@MainActor
protocol WatchlistRepository: Sendable {

    /// Emits the current watchlist immediately on subscribe, then on every change.
    var watchlist: AnyPublisher<Watchlist, Never> { get }

    /// The latest value, for callers that need it without subscribing.
    var current: Watchlist { get }

    /// Stars an unwatched coin, unstars a watched one.
    func toggle(_ coinID: String) throws

    func remove(_ coinID: String) throws

    /// Applies a drag-to-reorder and persists the new order.
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) throws
}
