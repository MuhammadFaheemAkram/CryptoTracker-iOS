//
//  Quote.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// One coin's price at one moment.
///
/// This is the unit the whole app is reactive about: Phase 3's `PriceTicker` publishes a
/// `[CoinID: Quote]` snapshot on every interval, and the market list, coin detail and
/// portfolio valuation all derive from that stream.
struct Quote: Sendable, Equatable, Identifiable {
    let coinID: String
    let price: Decimal
    /// Percentage change over 24 hours, e.g. `2.41` for +2.41 %.
    let change24hPct: Double
    let updatedAt: Date
    /// Phase 7A: older than its source allows, decided by the server's clock. Shown as old, never as live.
    var isStale = false

    var id: String { coinID }
}
