//
//  MarketCoin.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// A coin as one row of the market: its identity, its current price, which way that price
/// just moved, and whether the user is watching it.
///
/// Assembled by the view model rather than stored anywhere. It is the output of joining
/// three independent inputs — static coin metadata, the live quote stream and the
/// watchlist — which is exactly the join Phase 3 hands to `CombineLatest`.
struct MarketCoin: Identifiable, Sendable, Equatable {
    let coin: Coin
    let quote: Quote
    let direction: PriceDirection
    let isWatched: Bool

    var id: String { coin.id }

    init(coin: Coin, quote: Quote, direction: PriceDirection = .flat, isWatched: Bool = false) {
        self.coin = coin
        self.quote = quote
        self.direction = direction
        self.isWatched = isWatched
    }
}

/// Everything one market load produces: the coins, plus an opening quote for each.
///
/// The seed carries both because a single payload describes both — separating them at the
/// service boundary would mean two loads of the same file.
struct MarketSeed: Sendable, Equatable {
    let coins: [Coin]
    let quotes: [String: Quote]

    static let empty = MarketSeed(coins: [], quotes: [:])
}
