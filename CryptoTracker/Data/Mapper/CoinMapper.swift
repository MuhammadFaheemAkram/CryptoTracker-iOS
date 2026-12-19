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

    // MARK: - Phase 7A: the API's payloads

    /// `GET /v1/market/coins` → coins plus the opening quotes. A coin with no price yet is in the catalogue
    /// but has no quote (the screens skip it until one arrives); a coin whose numbers don't parse is left out
    /// rather than failing the whole market: one bad row must not blank 32 good ones.
    static func seed(from dto: MarketCoinsDTO) -> MarketSeed {
        var coins: [Coin] = []
        var quotes: [String: Quote] = [:]
        for coinDTO in dto.coins {
            guard let coin = try? coin(from: coinDTO) else { continue }
            coins.append(coin)
            if let quoteDTO = coinDTO.quote, let quote = try? quote(from: quoteDTO, coinID: coin.id) {
                quotes[coin.id] = quote
            }
        }
        return MarketSeed(coins: coins, quotes: quotes)
    }

    static func coin(from dto: MarketCoinDTO) throws -> Coin {
        Coin(
            id: dto.id,
            symbol: dto.symbol,
            name: dto.name,
            // Unranked coins sort last.
            rank: dto.rank ?? Int.max,
            marketCap: try decimal(dto.marketCap ?? "0"),
            volume24h: try decimal(dto.volume24h ?? "0"),
            circulatingSupply: try decimal(dto.circulatingSupply ?? "0"),
            // Null = no fixed supply. Zero is how the detail screen already says "no ratio to show".
            totalSupply: try decimal(dto.totalSupply ?? "0"),
            allTimeHigh: try decimal(dto.allTimeHigh ?? "0"),
            sparkline: dto.sparkline7d ?? []
        )
    }

    static func quote(from dto: QuoteDTO, coinID: String? = nil) throws -> Quote {
        guard let id = coinID ?? dto.coinId, let updatedAt = APIDate.parse(dto.updatedAt) else {
            throw AppError.decoding
        }
        return Quote(
            coinID: id,
            price: try decimal(dto.price),
            change24hPct: dto.change24hPct ?? 0,
            updatedAt: updatedAt,
            isStale: dto.stale ?? false
        )
    }

    /// `GET /v1/market/quotes` → quotes by coin. Unparsable entries are skipped.
    static func quotes(from dto: MarketQuotesDTO) -> [String: Quote] {
        var quotes: [String: Quote] = [:]
        for quoteDTO in dto.quotes {
            if let quote = try? quote(from: quoteDTO) {
                quotes[quote.coinID] = quote
            }
        }
        return quotes
    }

    /// A chart's closed buckets → points, at each bucket's start, drawing `close`.
    static func chartPoints(from dto: ChartDTO) -> [PricePoint] {
        dto.points.compactMap { point in
            guard let date = APIDate.parse(point.time), let close = try? decimal(point.close) else { return nil }
            return PricePoint(date: date, price: close)
        }
    }

    /// `GET /v1/fx` → rates by currency (the ones this app offers, that parse).
    static func rates(from dto: FxRatesDTO) -> [Currency: Decimal] {
        var rates: [Currency: Decimal] = [:]
        for (code, text) in dto.rates {
            if let currency = Currency.from(code: code), let rate = try? decimal(text), rate > 0 {
                rates[currency] = rate
            }
        }
        return rates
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
    static func decimal(_ string: String) throws -> Decimal {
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
