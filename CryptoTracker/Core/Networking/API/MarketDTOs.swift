//
//  MarketDTOs.swift
//  CryptoTracker
//
//  Phase 7A: the public market endpoints' JSON, exactly as the API sends it (docs/API_CONTRACT.md).
//

import Foundation

// The API writes camelCase, so these decode with plain `JSONDecoder()`: no key strategy, no CodingKeys.
// Money arrives as TEXT ("67240.5") and is parsed into `Decimal` by the mappers, never through `Double`
// (see CoinMapper). Fields the server may leave out are optionals; the mapper decides what "missing" means.

/// `GET /v1/market/coins`: the catalogue, each coin with its latest quote.
nonisolated struct MarketCoinsDTO: Decodable, Sendable, Equatable {
    let currency: String?
    let coins: [MarketCoinDTO]
}

nonisolated struct MarketCoinDTO: Decodable, Sendable, Equatable {
    let id: String
    let symbol: String
    let name: String
    /// Null for a coin the source doesn't rank.
    let rank: Int?
    let marketCap: String?
    let volume24h: String?
    let circulatingSupply: String?
    /// Null = no fixed supply (Ethereum), which is a real fact, not a missing value.
    let totalSupply: String?
    let allTimeHigh: String?
    let sparkline7d: [Double]?
    /// Null until the coin has a first price.
    let quote: QuoteDTO?
}

/// One price. In `/market/coins` it sits inside its coin (no `coinId`); in `/market/quotes` it carries one.
nonisolated struct QuoteDTO: Decodable, Sendable, Equatable {
    let coinId: String?
    let price: String
    let change24hPct: Double?
    let source: String?
    /// When the price was TRUE, not when it was sent.
    let updatedAt: String
    /// Older than its source allows: show it as old, never as live.
    let stale: Bool?
}

/// `GET /v1/market/quotes`: every price, numbered. `seq` only grows, so an answer that arrives late (a slow
/// poll overtaken by a faster one) can be recognised and ignored.
nonisolated struct MarketQuotesDTO: Decodable, Sendable, Equatable {
    let currency: String?
    let seq: Int64
    let quotes: [QuoteDTO]
}

/// `GET /v1/market/coins/{id}/chart?range=`: closed buckets, oldest first.
nonisolated struct ChartDTO: Decodable, Sendable, Equatable {
    let coinId: String
    let currency: String?
    let range: String
    let resolution: String?
    let nextUpdateAt: String?
    let points: [ChartPointDTO]
}

nonisolated struct ChartPointDTO: Decodable, Sendable, Equatable {
    /// The bucket's START.
    let time: String
    let open: String
    let high: String
    let low: String
    /// What a line chart draws.
    let close: String
    let volume: String?
}

/// `GET /v1/fx[?date=]`: the ECB's rates in force on a day. 1 USD = rate × currency.
nonisolated struct FxRatesDTO: Decodable, Sendable, Equatable {
    let base: String?
    /// The ECB business day the rates were published (Friday's on a Sunday). Null: no rates at all yet.
    let date: String?
    let rates: [String: String]
    let stale: Bool?
}

/// Every error body: `{detail, code, requestId?, errors?}`. `detail` is for people, `code` for code.
nonisolated struct APIErrorDTO: Decodable, Sendable, Equatable {
    let detail: String
    let code: String
    let requestId: String?
    let errors: [FieldErrorDTO]?
}

nonisolated struct FieldErrorDTO: Decodable, Sendable, Equatable {
    let field: String?
    let message: String
}
