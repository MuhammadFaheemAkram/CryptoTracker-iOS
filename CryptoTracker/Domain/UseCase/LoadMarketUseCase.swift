//
//  LoadMarketUseCase.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Loads the market seed.
///
/// A use case per verb keeps view models honest: `MarketViewModel` holds one dependency it
/// can name, instead of a repository it could reach into for anything. The indirection
/// looks thin here and earns its keep the moment loading also has to warm a cache or merge
/// a watchlist — that grows *inside* this type rather than inside the view model.
@MainActor
struct LoadMarketUseCase {
    private let repository: MarketRepository

    init(repository: MarketRepository) {
        self.repository = repository
    }

    func execute() async throws -> MarketSeed {
        try await repository.loadSeed()
    }
}
