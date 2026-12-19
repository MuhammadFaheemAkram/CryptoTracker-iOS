//
//  FakeMarketService.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Serves the bundled market seed, standing in for a network call.
///
/// It behaves like a real service in the ways that matter to callers: it takes time, it
/// can fail, and it hands back DTOs that still need decoding and mapping. Screens
/// therefore have to handle loading and error states honestly rather than getting data
/// synchronously and pretending those states exist.
/// An offline market for SwiftUI previews and tests (Phase 7A: the app itself runs on `APIMarketService`).
///
/// Serves the bundled `coins_seed.json` in the API's shapes, so everything above the service runs exactly as it
/// does against the server. Quotes don't move; a test that needs movement sets `quotesOverride`.
@MainActor
final class FakeMarketService: MarketService {
    static let seedResourceName = "coins_seed"

    /// Flip to exercise the error path end to end without editing any call site.
    var shouldThrowError: Bool
    private let latency: Duration
    private let resourceName: String
    private let bundle: Bundle
    private var seq: Int64 = 0

    /// What `quotes()` answers instead of the seed's prices.
    var quotesOverride: [QuoteDTO]?
    /// What `fx(date:)` answers: 1 USD = rate × currency.
    var rates: [String: String] = ["USD": "1", "EUR": "0.92", "GBP": "0.78", "JPY": "150"]
    /// Every chart range asked for, for tests.
    private(set) var chartRequests: [ChartRange] = []

    init(
        shouldThrowError: Bool = false,
        latency: Duration = .milliseconds(600),
        resourceName: String = FakeMarketService.seedResourceName,
        bundle: Bundle = .main
    ) {
        self.shouldThrowError = shouldThrowError
        self.latency = latency
        self.resourceName = resourceName
        self.bundle = bundle
    }

    func coins() async throws -> MarketCoinsDTO {
        try await Task.sleep(for: latency)
        if shouldThrowError { throw AppError.network }
        let seed = try Self.decode(resourceName, from: bundle)
        return MarketCoinsDTO(currency: "USD", coins: seed.map(Self.marketCoin))
    }

    func quotes() async throws -> MarketQuotesDTO {
        if shouldThrowError { throw AppError.network }
        seq += 1
        if let quotesOverride {
            return MarketQuotesDTO(currency: "USD", seq: seq, quotes: quotesOverride)
        }
        let seed = try Self.decode(resourceName, from: bundle)
        return MarketQuotesDTO(currency: "USD", seq: seq, quotes: seed.map { Self.quote($0, withID: true) })
    }

    func chart(coinID: String, range: ChartRange) async throws -> ChartDTO {
        chartRequests.append(range)
        if shouldThrowError { throw AppError.network }
        let seed = try Self.decode(resourceName, from: bundle)
        guard let coin = seed.first(where: { $0.id == coinID }) else {
            throw AppError.server(message: "Coin not found.", code: "NOT_FOUND", statusCode: 404)
        }
        // The seed's 7-day sparkline, spread over the range: plausible enough for a preview.
        let span = range.seconds
        let step = span / Double(max(coin.sparkline7d.count - 1, 1))
        let end = Date.now
        let points = coin.sparkline7d.enumerated().map { index, value in
            let text = String(describing: Decimal(value))
            return ChartPointDTO(
                time: APIDate.format(end.addingTimeInterval(-span + Double(index) * step)),
                open: text, high: text, low: text, close: text, volume: nil
            )
        }
        return ChartDTO(coinId: coinID, currency: "USD", range: range.apiValue, resolution: nil, nextUpdateAt: nil, points: points)
    }

    func fx(date: String?) async throws -> FxRatesDTO {
        if shouldThrowError { throw AppError.network }
        return FxRatesDTO(base: "USD", date: date ?? PortfolioCalculator.utcDay(.now), rates: rates, stale: false)
    }

    // MARK: - The seed, in the API's shapes

    private static func marketCoin(_ dto: CoinDTO) -> MarketCoinDTO {
        MarketCoinDTO(
            id: dto.id,
            symbol: dto.symbol,
            name: dto.name,
            rank: dto.marketCapRank,
            marketCap: dto.marketCap,
            volume24h: dto.totalVolume,
            circulatingSupply: dto.circulatingSupply,
            totalSupply: dto.totalSupply,
            allTimeHigh: dto.allTimeHigh,
            sparkline7d: dto.sparkline7d,
            quote: quote(dto, withID: false)
        )
    }

    private static func quote(_ dto: CoinDTO, withID: Bool) -> QuoteDTO {
        QuoteDTO(
            coinId: withID ? dto.id : nil,
            price: dto.currentPrice,
            change24hPct: dto.priceChangePercentage24h,
            source: "seed",
            // A fixed time: the seed never moves, and "never backwards" keeps the first price shown.
            updatedAt: "2026-12-13T12:00:00.000Z",
            stale: false
        )
    }

    /// Decodes a bundled seed file.
    ///
    /// Key mapping is spelled out in `CoinDTO.CodingKeys` rather than left to
    /// `.convertFromSnakeCase` — see the note there. `SeedDecodingTests` pins every key,
    /// because a mismatch would otherwise surface as a blank screen at launch.
    nonisolated static func decode(
        _ resourceName: String,
        from bundle: Bundle = .main
    ) throws -> [CoinDTO] {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
            throw AppError.missingResource("\(resourceName).json")
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(MarketSeedDTO.self, from: data).coins
        } catch {
            // The underlying `DecodingError` names the offending key and path, which is
            // the only useful thing to know when a payload changes shape.
            assertionFailure("Failed to decode \(resourceName).json: \(error)")
            throw AppError.decoding
        }
    }
}
