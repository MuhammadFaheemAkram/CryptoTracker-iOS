//
//  DefaultMarketRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// The shipping `MarketRepository`: fetch DTOs from the service, map them to domain
/// models, and hand the resulting prices to the ticker so the live stream carries on from
/// exactly where the load stopped.
///
/// Thin by design. A repository's value is the boundary it draws, not the logic it holds —
/// if this type starts making decisions about sorting or formatting, those belong upstream
/// in a use case or a view model.
@MainActor
final class DefaultMarketRepository: MarketRepository {
    private let service: MarketService
    private let ticker: PriceTicker
    private let coinsSubject = CurrentValueSubject<[Coin], Never>([])
    private var index: [String: Coin] = [:]

    init(service: MarketService, ticker: PriceTicker) {
        self.service = service
        self.ticker = ticker
    }

    // MARK: - One-shot load

    func loadSeed() async throws -> MarketSeed {
        let dtos = try await service.coins()
        let seed = try CoinMapper.seed(from: dtos)

        // Seeding here rather than at the call site means every path that loads the market
        // also starts the stream from the right prices — there is no way to end up with a
        // list showing one set of numbers and a ticker moving another.
        ticker.seed(seed.quotes)

        index = Dictionary(uniqueKeysWithValues: seed.coins.map { ($0.id, $0) })
        coinsSubject.send(seed.coins)

        return seed
    }

    // MARK: - Catalogue

    var coins: AnyPublisher<[Coin], Never> { coinsSubject.eraseToAnyPublisher() }

    func coin(id: String) -> Coin? { index[id] }

    // MARK: - Live stream

    var quotes: AnyPublisher<[String: Quote], Never> { ticker.quotes }

    var isLive: Bool { ticker.isRunning }

    var interval: TickInterval { ticker.interval }

    func startLiveUpdates() { ticker.start() }

    func stopLiveUpdates() { ticker.stop() }

    func setInterval(_ interval: TickInterval) { ticker.setInterval(interval) }
}
