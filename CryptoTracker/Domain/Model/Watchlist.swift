//
//  Watchlist.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The coins a user is watching, in their own order.
///
/// Carries both representations the app needs, because it needs both constantly: the
/// Watchlist screen renders `coinIDs` in order, and every market row asks `contains(_:)`
/// to decide whether its star is filled. Building a `Set` at each call site — thirty-two
/// times per tick — is the kind of quiet waste that only shows up under a profiler.
struct Watchlist: Sendable, Equatable {
    /// Ordered by the user's own arrangement.
    let coinIDs: [String]

    private let members: Set<String>

    static let empty = Watchlist(coinIDs: [])

    init(coinIDs: [String]) {
        self.coinIDs = coinIDs
        self.members = Set(coinIDs)
    }

    func contains(_ coinID: String) -> Bool {
        members.contains(coinID)
    }

    var isEmpty: Bool { coinIDs.isEmpty }
    var count: Int { coinIDs.count }

    /// Position in the user's ordering, used to sort watchlist rows.
    func position(of coinID: String) -> Int? {
        coinIDs.firstIndex(of: coinID)
    }
}
