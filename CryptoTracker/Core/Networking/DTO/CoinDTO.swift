//
//  CoinDTO.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The wire format for one coin, mirroring the payload rather than the app's needs.
///
/// Two things about it are deliberate:
///
/// **Money arrives as strings.** A JSON number is an IEEE-754 double, which cannot hold
/// `0.1` — decoding `67240.50` through `Double` and back is a lossy round trip. Real
/// exchange APIs (Coinbase, Kraken) transport decimal quantities as strings for exactly
/// this reason, and the mapper parses them into `Decimal`.
///
/// **`iconName` is decoded and then dropped.** The payload advertises artwork the app does
/// not ship — glyphs are generated from the coin identifier instead. It stays here because
/// a DTO's job is to describe the payload truthfully; deciding it is irrelevant is the
/// mapper's job. That split is the clearest small example of why DTO and domain are
/// separate types.
struct CoinDTO: Decodable, Sendable, Equatable {
    let id: String
    let symbol: String
    let name: String
    let marketCapRank: Int
    let iconName: String
    let currentPrice: String
    let priceChangePercentage24h: Double
    let marketCap: String
    let totalVolume: String
    let circulatingSupply: String
    let totalSupply: String
    let allTimeHigh: String
    let sparkline7d: [Double]

    /// Spelled out rather than relying on `.convertFromSnakeCase`.
    ///
    /// That strategy capitalises each underscore-separated component, so
    /// `price_change_percentage_24h` becomes `priceChangePercentage24H` and `sparkline_7d`
    /// becomes `sparkline7D` — capital letters after the digits. Any property named the
    /// way a Swift developer would write it then fails to decode, at runtime, with a
    /// `keyNotFound` that points at the key you thought you had. Explicit keys cost eleven
    /// lines and remove the whole category.
    enum CodingKeys: String, CodingKey {
        case id
        case symbol
        case name
        case marketCapRank = "market_cap_rank"
        case iconName = "icon_name"
        case currentPrice = "current_price"
        case priceChangePercentage24h = "price_change_percentage_24h"
        case marketCap = "market_cap"
        case totalVolume = "total_volume"
        case circulatingSupply = "circulating_supply"
        case totalSupply = "total_supply"
        case allTimeHigh = "all_time_high"
        case sparkline7d = "sparkline_7d"
    }
}

/// The seed file's root object. Payloads are wrapped rather than bare arrays so the shape
/// can gain metadata (a timestamp, paging) without breaking the decoder.
struct MarketSeedDTO: Decodable, Sendable, Equatable {
    let coins: [CoinDTO]
}
