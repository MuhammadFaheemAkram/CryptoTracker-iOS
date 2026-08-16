//
//  QuoteSnapshot.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// A market snapshot: every coin's current quote, plus which way each one just moved.
///
/// A raw `[CoinID: Quote]` cannot answer "which way did this move?" — direction is a fact
/// about *two* snapshots, not one. Combine's `scan` is the operator for exactly that: it
/// carries the previous value forward, and `advanced(to:)` is the pure function it calls.
///
/// Keeping the comparison here rather than inside the operator closure means the whole of
/// the reactive behaviour can be tested without subscribing to anything.
struct QuoteSnapshot: Sendable, Equatable {
    let quotes: [String: Quote]
    let directions: [String: PriceDirection]

    static let empty = QuoteSnapshot(quotes: [:], directions: [:])

    init(quotes: [String: Quote], directions: [String: PriceDirection] = [:]) {
        self.quotes = quotes
        self.directions = directions
    }

    /// Produces the next snapshot by comparing each incoming price with this one's.
    ///
    /// A coin appearing for the first time is `.flat`, not `.up` — there is no previous
    /// price to have risen from, and flashing every row green on the first tick would be
    /// a lie the user notices.
    func advanced(to next: [String: Quote]) -> QuoteSnapshot {
        var directions: [String: PriceDirection] = [:]
        directions.reserveCapacity(next.count)

        for (id, quote) in next {
            guard let previous = quotes[id] else {
                directions[id] = .flat
                continue
            }
            directions[id] = PriceDirection(previous: previous.price, current: quote.price)
        }

        return QuoteSnapshot(quotes: next, directions: directions)
    }

    func direction(for coinID: String) -> PriceDirection {
        directions[coinID] ?? .flat
    }
}
