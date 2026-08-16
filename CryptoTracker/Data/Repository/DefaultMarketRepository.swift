//
//  DefaultMarketRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The shipping `MarketRepository`: fetch DTOs from the service, map them to domain models.
///
/// Thin by design. A repository's value is the boundary it draws, not the logic it holds —
/// if this type starts making decisions about sorting or formatting, those belong upstream
/// in a use case or a view model.
final class DefaultMarketRepository: MarketRepository {
    private let service: MarketService

    init(service: MarketService) {
        self.service = service
    }

    func loadSeed() async throws -> MarketSeed {
        let dtos = try await service.coins()
        return try CoinMapper.seed(from: dtos)
    }
}
