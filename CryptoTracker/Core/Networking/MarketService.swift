//
//  MarketService.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The market data source, shaped exactly as it would be against a real API.
///
/// One `async` method returning DTOs. A `URLSessionMarketService` would conform to this
/// without a single change above it — the fake exists because there is no backend, not
/// because the app is designed around one.
protocol MarketService: Sendable {
    /// Fetches metadata and the opening price for every coin in the market.
    func coins() async throws -> [CoinDTO]
}
