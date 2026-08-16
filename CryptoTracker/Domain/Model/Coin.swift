//
//  Coin.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// A coin's identity and the facts about it that do not change tick to tick.
///
/// Everything that *does* move — price, 24h change — lives in `Quote`. Splitting them is
/// what lets the Phase 3 ticker publish a fresh `[CoinID: Quote]` snapshot on every
/// interval without re-sending forty coins' worth of names and supply figures.
struct Coin: Identifiable, Sendable, Equatable {
    let id: String
    /// Ticker, stored lower-cased as the payload sends it; the UI upper-cases for display.
    let symbol: String
    let name: String
    /// Market-cap rank, 1-based. The default sort order.
    let rank: Int
    let marketCap: Decimal
    let volume24h: Decimal
    let circulatingSupply: Decimal
    let totalSupply: Decimal
    let allTimeHigh: Decimal
    /// Seven days of price points from the seed, used for the row sparkline.
    ///
    /// `Double` rather than `Decimal` because these are only ever plotted — they are never
    /// summed, compared for equality, or shown as money.
    let sparkline: [Double]
}
