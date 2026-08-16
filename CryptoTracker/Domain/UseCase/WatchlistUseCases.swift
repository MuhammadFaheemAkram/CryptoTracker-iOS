//
//  WatchlistUseCases.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Streams the user's starred coins.
///
/// Three screens subscribe to this — Market, Watchlist and Coin Detail — which is exactly
/// why watch state is a stream. Tapping a star on one updates all three without any of
/// them telling the others.
@MainActor
struct ObserveWatchlistUseCase {
    private let repository: WatchlistRepository

    init(repository: WatchlistRepository) {
        self.repository = repository
    }

    func execute() -> AnyPublisher<Watchlist, Never> {
        repository.watchlist
    }
}

/// Stars an unwatched coin, unstars a watched one.
@MainActor
struct ToggleWatchUseCase {
    private let repository: WatchlistRepository

    init(repository: WatchlistRepository) {
        self.repository = repository
    }

    func execute(_ coinID: String) throws {
        try repository.toggle(coinID)
    }
}

/// Removes a coin from the watchlist — the swipe action, which is not a toggle: swiping a
/// row that is somehow not watched should still leave it unwatched.
@MainActor
struct RemoveFromWatchlistUseCase {
    private let repository: WatchlistRepository

    init(repository: WatchlistRepository) {
        self.repository = repository
    }

    func execute(_ coinID: String) throws {
        try repository.remove(coinID)
    }
}

/// Persists a drag-to-reorder.
@MainActor
struct ReorderWatchlistUseCase {
    private let repository: WatchlistRepository

    init(repository: WatchlistRepository) {
        self.repository = repository
    }

    func execute(fromOffsets offsets: IndexSet, toOffset destination: Int) throws {
        try repository.move(fromOffsets: offsets, toOffset: destination)
    }
}
