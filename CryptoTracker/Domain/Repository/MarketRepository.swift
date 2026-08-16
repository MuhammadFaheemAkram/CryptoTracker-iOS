//
//  MarketRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Access to market data, as the domain layer needs it.
///
/// The protocol lives here rather than next to its implementation on purpose: use cases
/// then depend on a description of what they need, and the concrete data source is a
/// choice made once at the composition root. It is also what lets tests substitute a fake
/// with no network, no bundle and no store.
///
/// Phase 3 adds the live side to this contract — an `AnyPublisher<[String: Quote], Never>`
/// backed by the price ticker — so a single repository covers both the one-shot seed and
/// the stream that follows it.
protocol MarketRepository: Sendable {
    /// Loads coin metadata together with an opening quote for each coin.
    func loadSeed() async throws -> MarketSeed
}
