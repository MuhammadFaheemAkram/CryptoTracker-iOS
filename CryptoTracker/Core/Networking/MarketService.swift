//
//  MarketService.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The market data source: the CryptoTracker API's public endpoints (Phase 7A).
///
/// Phase 2 shaped this as "one async method returning DTOs" so that a real backend could replace the fake
/// without a single change above it. Phase 7A is that change: `APIMarketService` conforms, and the fake now
/// lives in the test target. The protocol gained the three things only a real market has: a fresh price
/// list, a coin's history, and the day's exchange rates.
///
/// Main-actor isolated because its only implementation sends through `APIClient` (main actor, for its shared
/// token refresh) and every caller is a main-actor repository. Decoding 32 coins is nothing.
@MainActor
protocol MarketService: AnyObject {
    /// `GET /v1/market/coins`: metadata plus the latest quote for every coin.
    func coins() async throws -> MarketCoinsDTO

    /// `GET /v1/market/quotes`: every price, with the server's `seq`.
    func quotes() async throws -> MarketQuotesDTO

    /// `GET /v1/market/coins/{id}/chart?range=`: closed buckets, oldest first.
    func chart(coinID: String, range: ChartRange) async throws -> ChartDTO

    /// `GET /v1/fx[?date=]`: the ECB rates in force on a day (nil: the newest).
    func fx(date: String?) async throws -> FxRatesDTO
}

/// The shipping implementation. No token: the market works without an account.
@MainActor
final class APIMarketService: MarketService {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func coins() async throws -> MarketCoinsDTO {
        try await client.send(.get("market/coins", isAuthenticated: false))
    }

    func quotes() async throws -> MarketQuotesDTO {
        try await client.send(.get("market/quotes", isAuthenticated: false))
    }

    func chart(coinID: String, range: ChartRange) async throws -> ChartDTO {
        try await client.send(.get(
            "market/coins/\(coinID)/chart",
            query: [URLQueryItem(name: "range", value: range.apiValue)],
            isAuthenticated: false
        ))
    }

    func fx(date: String?) async throws -> FxRatesDTO {
        try await client.send(.get(
            "fx",
            query: date.map { [URLQueryItem(name: "date", value: $0)] } ?? [],
            isAuthenticated: false
        ))
    }
}
