//
//  TestFixtures.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
@testable import CryptoTracker

// MARK: - Domain builders

extension Coin {
    /// A coin with sensible defaults, so each test overrides only the field it is about.
    static func fixture(
        id: String = "bitcoin",
        symbol: String = "btc",
        name: String = "Bitcoin",
        rank: Int = 1,
        marketCap: Decimal = 1_000_000_000,
        volume24h: Decimal = 50_000_000,
        circulatingSupply: Decimal = 19_000_000,
        totalSupply: Decimal = 21_000_000,
        allTimeHigh: Decimal = 73_750,
        sparkline: [Double] = [1, 2, 3]
    ) -> Coin {
        Coin(
            id: id,
            symbol: symbol,
            name: name,
            rank: rank,
            marketCap: marketCap,
            volume24h: volume24h,
            circulatingSupply: circulatingSupply,
            totalSupply: totalSupply,
            allTimeHigh: allTimeHigh,
            sparkline: sparkline
        )
    }
}

extension Quote {
    static func fixture(
        coinID: String = "bitcoin",
        price: Decimal = 100,
        change24hPct: Double = 0,
        updatedAt: Date = Date(timeIntervalSince1970: 0)
    ) -> Quote {
        Quote(coinID: coinID, price: price, change24hPct: change24hPct, updatedAt: updatedAt)
    }
}

extension CoinDTO {
    static func fixture(
        id: String = "bitcoin",
        symbol: String = "btc",
        name: String = "Bitcoin",
        marketCapRank: Int = 1,
        iconName: String = "bitcoin",
        currentPrice: String = "67240.50",
        priceChangePercentage24h: Double = 2.41,
        marketCap: String = "1324500000000",
        totalVolume: String = "42180000000",
        circulatingSupply: String = "19710000",
        totalSupply: String = "21000000",
        allTimeHigh: String = "73750.07",
        sparkline7d: [Double] = [1, 2, 3]
    ) -> CoinDTO {
        CoinDTO(
            id: id,
            symbol: symbol,
            name: name,
            marketCapRank: marketCapRank,
            iconName: iconName,
            currentPrice: currentPrice,
            priceChangePercentage24h: priceChangePercentage24h,
            marketCap: marketCap,
            totalVolume: totalVolume,
            circulatingSupply: circulatingSupply,
            totalSupply: totalSupply,
            allTimeHigh: allTimeHigh,
            sparkline7d: sparkline7d
        )
    }
}

// MARK: - A small, hand-built market

enum TestMarket {
    /// Four coins with deliberately conflicting orders: alphabetical, by price and by
    /// change each produce a different sequence, so a sorting test cannot pass by accident.
    ///
    /// | coin     | rank | price  | change |
    /// |----------|------|--------|--------|
    /// | Bitcoin  | 1    | 67240  | +2.41  |
    /// | Ethereum | 2    |  3512  | -1.24  |
    /// | Solana   | 3    |   148  | +6.08  |
    /// | Aptos    | 4    |     8  | -4.18  |
    static let coins: [Coin] = [
        .fixture(id: "bitcoin", symbol: "btc", name: "Bitcoin", rank: 1),
        .fixture(id: "ethereum", symbol: "eth", name: "Ethereum", rank: 2),
        .fixture(id: "solana", symbol: "sol", name: "Solana", rank: 3),
        .fixture(id: "aptos", symbol: "apt", name: "Aptos", rank: 4)
    ]

    static let quotes: [String: Quote] = [
        "bitcoin": .fixture(coinID: "bitcoin", price: Decimal(string: "67240.50")!, change24hPct: 2.41),
        "ethereum": .fixture(coinID: "ethereum", price: Decimal(string: "3512.18")!, change24hPct: -1.24),
        "solana": .fixture(coinID: "solana", price: Decimal(string: "148.92")!, change24hPct: 6.08),
        "aptos": .fixture(coinID: "aptos", price: Decimal(string: "8.64")!, change24hPct: -4.18)
    ]

    static let seed = MarketSeed(coins: coins, quotes: quotes)
}

// MARK: - Fakes

/// A `MarketRepository` that returns whatever the test tells it to, and whose "live"
/// stream is driven by hand.
///
/// Conforming to the domain protocol rather than subclassing anything real is what keeps
/// view-model tests free of the bundle, JSON and timers. `emit(_:)` stands in for a tick,
/// so a test can move the market one step at a time instead of waiting for one.
@MainActor
final class StubMarketRepository: MarketRepository {
    var result: Result<MarketSeed, AppError>
    var delay: Duration

    private let subject = CurrentValueSubject<[String: Quote], Never>([:])
    private let coinsSubject = CurrentValueSubject<[Coin], Never>([])

    private(set) var isLive = false
    private(set) var interval: TickInterval = .standard
    private(set) var startCount = 0
    private(set) var stopCount = 0

    init(seed: MarketSeed = TestMarket.seed, delay: Duration = .zero) {
        self.result = .success(seed)
        self.delay = delay
    }

    init(failure: AppError, delay: Duration = .zero) {
        self.result = .failure(failure)
        self.delay = delay
    }

    var quotes: AnyPublisher<[String: Quote], Never> { subject.eraseToAnyPublisher() }

    var coins: AnyPublisher<[Coin], Never> { coinsSubject.eraseToAnyPublisher() }

    func coin(id: String) -> Coin? {
        coinsSubject.value.first { $0.id == id }
    }

    func loadSeed() async throws -> MarketSeed {
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
        let seed = try result.get()
        coinsSubject.send(seed.coins)
        subject.send(seed.quotes)
        return seed
    }

    func startLiveUpdates() {
        isLive = true
        startCount += 1
    }

    func stopLiveUpdates() {
        isLive = false
        stopCount += 1
    }

    func setInterval(_ interval: TickInterval) {
        self.interval = interval
    }

    /// Pushes a snapshot into the stream, exactly as a tick would.
    func emit(_ quotes: [String: Quote]) {
        subject.send(quotes)
    }

    /// Convenience: move one coin's price and republish everything else unchanged.
    func move(_ coinID: String, to price: Decimal, change24hPct: Double? = nil) {
        var next = subject.value
        guard let existing = next[coinID] else { return }
        next[coinID] = Quote(
            coinID: coinID,
            price: price,
            change24hPct: change24hPct ?? existing.change24hPct,
            updatedAt: existing.updatedAt.addingTimeInterval(1)
        )
        subject.send(next)
    }
}

/// A `MarketService` backed by in-memory DTOs.
struct StubMarketService: MarketService {
    var dtos: [CoinDTO] = [.fixture()]
    var failure: AppError?

    func coins() async throws -> [CoinDTO] {
        if let failure { throw failure }
        return dtos
    }
}

// MARK: - Settings

/// A settings store backed by a throwaway `UserDefaults` suite.
///
/// Every test that needs settings gets its own, so nothing leaks into the simulator's
/// shared defaults or into another test.
@MainActor
func makeTestSettingsStore(
    currency: Currency = .usd,
    tickInterval: TickInterval = .standard,
    appearance: AppearanceMode = .system
) -> UserDefaultsSettingsStore {
    let defaults = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
    let store = UserDefaultsSettingsStore(defaults: defaults)
    store.setCurrency(currency)
    store.setTickInterval(tickInterval)
    store.setAppearance(appearance)
    return store
}
