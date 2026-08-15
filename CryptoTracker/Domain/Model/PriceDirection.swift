//
//  PriceDirection.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Which way a price moved on the most recent tick.
///
/// Phase 3 derives this with a Combine `scan`, which compares each snapshot against the
/// previous one. It lives in the domain layer rather than the design system because it
/// describes a fact about the market, not a colour — the mapping to green/red is a
/// presentation concern (see `PriceDirection+Theme`).
enum PriceDirection: String, Sendable, Equatable, CaseIterable {
    case up
    case down
    case flat

    /// Compares two prices for the same coin. Equal prices are `.flat`, so an unchanged
    /// row never flashes.
    init(previous: Decimal, current: Decimal) {
        if current > previous {
            self = .up
        } else if current < previous {
            self = .down
        } else {
            self = .flat
        }
    }
}
