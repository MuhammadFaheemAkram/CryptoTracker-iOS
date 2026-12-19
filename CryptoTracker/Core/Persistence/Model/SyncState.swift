//
//  SyncState.swift
//  CryptoTracker
//
//  Phase 7A: where a stored row stands with the server.
//

import Foundation

/// A row's place in the sync, stored as text (SwiftData keeps an enum's raw value best as a plain String).
///
/// SwiftData is the truth for the screens: a tap writes the store and returns at once, offline or not, and
/// marks the row pending. `SyncEngine` sends pending rows and then replaces the confirmed ones with the
/// server's copy. Like a letter tray: "to post" (pending) and "filed" (synced).
nonisolated enum SyncState: String, Sendable {
    /// The server has exactly this.
    case synced
    /// Watchlist: starred here, not yet on the server.
    case pendingAdd
    /// Watchlist: unstarred here. Hidden from the screens, kept until the server has it too.
    case pendingRemove
    /// Portfolio: made here, never sent (or sent and the answer was lost: the same id makes that safe).
    case pendingCreate
    /// Portfolio: on the server, edited here.
    case pendingUpdate
    /// Portfolio: on the server, deleted here. Hidden from the screens.
    case pendingDelete
}
