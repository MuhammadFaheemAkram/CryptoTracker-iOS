//
//  CoinMapper.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Turns wire DTOs into domain models.
///
/// This is the only place that knows the payload transports money as strings, and the only
/// place that decides `iconName` is not something the app needs. Everything above works in
/// `Decimal` and never sees a `CoinDTO`.
enum CoinMapper {

    /// Maps a whole payload into coins plus their opening quotes.
    ///
    /// `now` is injected so seeded quotes get a deterministic timestamp in tests rather
    /// than whatever the clock said mid-assertion.
    static func seed(from dtos: [CoinDTO], now: Date = .now) throws -> MarketSeed {
        var coins: [Coin] = []
        var quotes: [String: Quote] = [:]
        coins.reserveCapacity(dtos.count)
        quotes.reserveCapacity(dtos.count)

        for dto in dtos {
            coins.append(try coin(from: dto))
            quotes[dto.id] = try quote(from: dto, at: now)
        }

        return MarketSeed(coins: coins, quotes: quotes)
    }

    static func coin(from dto: CoinDTO) throws -> Coin {
        Coin(
            id: dto.id,
            symbol: dto.symbol,
            name: dto.name,
            rank: dto.marketCapRank,
            marketCap: try decimal(dto.marketCap),
            volume24h: try decimal(dto.totalVolume),
            circulatingSupply: try decimal(dto.circulatingSupply),
            totalSupply: try decimal(dto.totalSupply),
            allTimeHigh: try decimal(dto.allTimeHigh),
            sparkline: dto.sparkline7d
        )
    }

    static func quote(from dto: CoinDTO, at date: Date) throws -> Quote {
        Quote(
            coinID: dto.id,
            price: try decimal(dto.currentPrice),
            change24hPct: dto.priceChangePercentage24h,
            updatedAt: date
        )
    }

    /// Parses a transported decimal string, strictly.
    ///
    /// Two traps live in this one line of standard library:
    ///
    /// - `Decimal(string:)` is **locale-sensitive**. On a device using a comma decimal
    ///   separator, `"67240.50"` parses as `6724050` — a coin shown at a hundred thousand
    ///   times its price. Pinning POSIX fixes that.
    /// - It also accepts any **valid prefix**: `"1,234.5 USD"` returns `1` rather than
    ///   `nil`. A price silently becoming a dollar is far worse than a failed load, so the
    ///   shape is validated before parsing.
    private static func decimal(_ string: String) throws -> Decimal {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        guard isWellFormed(trimmed),
              let value = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX"))
        else {
            throw AppError.decoding
        }
        return value
    }

    /// An optional sign, ASCII digits, and at most one decimal point — the entire grammar
    /// a transported money value is allowed to use.
    private static func isWellFormed(_ string: String) -> Bool {
        var characters = Substring(string)
        if characters.first == "-" || characters.first == "+" {
            characters = characters.dropFirst()
        }

        var hasDigits = false
        var hasPoint = false
        for character in characters {
            if character.isASCII, character.isNumber {
                hasDigits = true
            } else if character == ".", !hasPoint {
                hasPoint = true
            } else {
                return false
            }
        }
        return hasDigits
    }
}
