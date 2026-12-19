//
//  MarketDataTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import Testing
@testable import CryptoTracker

/// The bundled seed is the app's only data source, so a broken key or a malformed number
/// is a launch-time failure. These cases move that failure to build time.
@Suite("Bundled seed")
@MainActor
struct SeedDecodingTests {

    private func decodeSeed() throws -> [CoinDTO] {
        // Unit tests are hosted inside the app process, so `Bundle.main` is the app bundle
        // that carries the resource.
        try FakeMarketService.decode(FakeMarketService.seedResourceName, from: .main)
    }

    @Test("The seed decodes and holds a full market")
    func seedDecodes() throws {
        let coins = try decodeSeed()
        #expect(coins.count == 32)
    }

    @Test("Snake-case keys map onto the DTO's properties")
    func keyMappingIsCorrect() throws {
        let coins = try decodeSeed()
        let bitcoin = try #require(coins.first { $0.id == "bitcoin" })

        // Each assertion pins one key the DTO has to translate. This suite caught
        // `.convertFromSnakeCase` producing `priceChangePercentage24H` and `sparkline7D`,
        // which is why `CoinDTO` spells its keys out.
        #expect(bitcoin.marketCapRank == 1)                     // market_cap_rank
        #expect(bitcoin.currentPrice == "67240.50")             // current_price
        #expect(bitcoin.priceChangePercentage24h == 2.41)       // price_change_percentage_24h
        #expect(bitcoin.totalVolume == "42180000000")           // total_volume
        #expect(bitcoin.circulatingSupply == "19710000")        // circulating_supply
        #expect(bitcoin.allTimeHigh == "73750.07")              // all_time_high
        #expect(bitcoin.iconName == "bitcoin")                  // icon_name
        #expect(bitcoin.sparkline7d.count == 24)                // sparkline_7d
    }

    @Test("Ranks are unique and contiguous from 1")
    func ranksAreWellFormed() throws {
        let ranks = try decodeSeed().map(\.marketCapRank).sorted()
        #expect(ranks == Array(1...ranks.count))
    }

    @Test("Identifiers and tickers are unique")
    func identifiersAreUnique() throws {
        let coins = try decodeSeed()
        #expect(Set(coins.map(\.id)).count == coins.count)
        #expect(Set(coins.map(\.symbol)).count == coins.count)
    }

    @Test("Every transported decimal parses")
    func everyDecimalParses() throws {
        let coins = try decodeSeed()
        let seed = try CoinMapper.seed(from: coins)

        #expect(seed.coins.count == coins.count)
        #expect(seed.quotes.count == coins.count)
        for coin in seed.coins {
            #expect(coin.marketCap > 0)
            #expect(try #require(seed.quotes[coin.id]).price > 0)
        }
    }

    @Test("Money survives the round trip exactly")
    func moneyIsExact() throws {
        // The whole reason prices are transported as strings: decoding 67240.50 through a
        // JSON number would go via a binary double.
        let coins = try decodeSeed()
        let bitcoin = try #require(coins.first { $0.id == "bitcoin" })
        let quote = try CoinMapper.quote(from: bitcoin, at: .now)

        #expect(quote.price == Decimal(string: "67240.50")!)
    }

    @Test("A missing resource is reported, not crashed on")
    func missingResource() {
        #expect(throws: AppError.missingResource("not_a_file.json")) {
            try FakeMarketService.decode("not_a_file", from: .main)
        }
    }
}

@Suite("Coin mapper")
struct CoinMapperTests {

    @Test("A DTO maps onto the domain model")
    func mapsFields() throws {
        let coin = try CoinMapper.coin(from: CoinDTO.fixture())

        #expect(coin.id == "bitcoin")
        #expect(coin.symbol == "btc")
        #expect(coin.name == "Bitcoin")
        #expect(coin.rank == 1)
        #expect(coin.marketCap == Decimal(string: "1324500000000")!)
        #expect(coin.volume24h == Decimal(string: "42180000000")!)
        #expect(coin.allTimeHigh == Decimal(string: "73750.07")!)
    }

    @Test("Quotes are stamped with the injected date, not the wall clock")
    func quoteUsesInjectedDate() throws {
        let when = Date(timeIntervalSince1970: 1_000)
        let quote = try CoinMapper.quote(from: .fixture(), at: when)

        #expect(quote.coinID == "bitcoin")
        #expect(quote.change24hPct == 2.41)
        #expect(quote.updatedAt == when)
    }

    @Test("A payload maps to coins keyed by identifier")
    func seedIsKeyedByIdentifier() throws {
        let dtos = [
            CoinDTO.fixture(id: "bitcoin"),
            CoinDTO.fixture(id: "ethereum", symbol: "eth", name: "Ethereum", marketCapRank: 2)
        ]
        let seed = try CoinMapper.seed(from: dtos)

        #expect(seed.coins.map(\.id) == ["bitcoin", "ethereum"])
        #expect(seed.quotes["ethereum"]?.coinID == "ethereum")
    }

    @Test(
        "A malformed decimal fails the mapping instead of silently becoming a prefix",
        arguments: ["", "   ", "not-a-number", "1,234.5 USD", "12.34.56", "67240.50 USD", "$67240.50"]
    )
    func malformedDecimalThrows(value: String) {
        // `Decimal(string:)` returns 1 for "1,234.5 USD" rather than nil — it takes any
        // valid prefix. A price quietly becoming a dollar is worse than a failed load.
        #expect(throws: AppError.decoding) {
            try CoinMapper.coin(from: .fixture(marketCap: value))
        }
    }

    @Test(
        "Well-formed values parse, including signs and micro-cap precision",
        arguments: [
            ("67240.50", Decimal(string: "67240.50")!),
            ("0.0000241", Decimal(string: "0.0000241")!),
            ("-12.5", Decimal(string: "-12.5")!),
            ("21000000", Decimal(21_000_000)),
            (" 42.5 ", Decimal(string: "42.5")!)
        ]
    )
    func wellFormedDecimalsParse(value: String, expected: Decimal) throws {
        let coin = try CoinMapper.coin(from: .fixture(marketCap: value))
        #expect(coin.marketCap == expected)
    }

    @Test("Decimal parsing is locale-independent")
    func parsingIgnoresDeviceLocale() throws {
        // Decimal(string:) defaults to the current locale, where a comma-separator region
        // would read "67240.50" as 6724050. The mapper pins POSIX to prevent that.
        let quote = try CoinMapper.quote(from: .fixture(currentPrice: "67240.50"), at: .now)
        #expect(quote.price == Decimal(string: "67240.50", locale: Locale(identifier: "en_US_POSIX"))!)
        #expect(quote.price < Decimal(100_000))
    }
}

@Suite("Fake market service")
@MainActor
struct FakeMarketServiceTests {

    @Test("Serves the bundled seed")
    func servesSeed() async throws {
        let service = FakeMarketService(latency: .zero)
        let answer = try await service.coins()
        #expect(answer.coins.count == 32)
        #expect(answer.coins.allSatisfy { $0.quote != nil })
    }

    @Test("The error toggle fails the call")
    func errorToggle() async {
        let service = FakeMarketService(shouldThrowError: true, latency: .zero)

        await #expect(throws: AppError.network) {
            try await service.coins()
        }
    }

    @Test("A missing seed file surfaces as a resource error")
    func missingSeedFile() async {
        let service = FakeMarketService(latency: .zero, resourceName: "no_such_seed")

        await #expect(throws: AppError.missingResource("no_such_seed.json")) {
            try await service.coins()
        }
    }

    @Test("The repository maps service output into domain models")
    @MainActor
    func repositoryMaps() async throws {
        let repository = DefaultMarketRepository(service: StubMarketService(), ticker: makeTicker())
        let seed = try await repository.loadSeed()

        #expect(seed.coins.count == 1)
        #expect(seed.coins.first?.name == "Bitcoin")
        #expect(seed.quotes["bitcoin"]?.price == Decimal(string: "67240.5")!)
    }

    @Test("Loading seeds the live stream, so both halves start from the same prices")
    @MainActor
    func repositorySeedsTheTicker() async throws {
        let ticker = makeTicker()
        let repository = DefaultMarketRepository(service: StubMarketService(), ticker: ticker)

        #expect(ticker.snapshot.isEmpty)
        _ = try await repository.loadSeed()

        #expect(ticker.snapshot["bitcoin"]?.price == Decimal(string: "67240.5")!)
    }

    @Test("A service failure propagates through the repository unchanged")
    @MainActor
    func repositoryPropagatesFailure() async {
        let repository = DefaultMarketRepository(
            service: StubMarketService(failure: .network),
            ticker: makeTicker()
        )

        await #expect(throws: AppError.network) {
            try await repository.loadSeed()
        }
    }
}

/// A ticker that never polls (these tests are about the catalogue).
@MainActor
private func makeTicker() -> PriceTicker {
    PriceTicker(stream: FakeLiveStream(), fetch: { (0, [:]) }, tickPublisher: { _ in Empty().eraseToAnyPublisher() })
}
