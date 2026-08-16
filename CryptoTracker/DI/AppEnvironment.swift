//
//  AppEnvironment.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The composition root.
///
/// One place builds the object graph — services, repositories, use cases, the price
/// ticker — and hands it to the view tree through `@Environment`. Nothing below this
/// point ever constructs its own dependency, which is what makes a screen swappable with
/// a fake in tests and previews.
///
/// Swapping `FakeMarketService` for a `URLSessionMarketService` is a change to the default
/// argument below and nothing else. Each remaining phase adds one layer here:
///
/// ```text
/// Phase 3  PriceTicker + ObserveQuotesUseCase
/// Phase 4  ModelContainer + WatchlistRepository
/// Phase 5  PortfolioRepository
/// Phase 6  SettingsStore
/// ```
@MainActor
@Observable
final class AppEnvironment {
    let router: Router

    // Data sources
    let marketService: MarketService

    // Repositories
    let marketRepository: MarketRepository

    // Use cases
    let loadMarket: LoadMarketUseCase

    init(
        marketService: MarketService = FakeMarketService(),
        router: Router = Router()
    ) {
        self.router = router
        self.marketService = marketService

        let marketRepository = DefaultMarketRepository(service: marketService)
        self.marketRepository = marketRepository
        self.loadMarket = LoadMarketUseCase(repository: marketRepository)
    }

    // MARK: - View models

    /// View models are made here rather than by the views themselves, so a screen receives
    /// its dependencies instead of reaching for them.
    func makeMarketViewModel() -> MarketViewModel {
        MarketViewModel(loadMarket: loadMarket)
    }

    // MARK: - Graphs

    /// The graph the shipping app runs on.
    static func live() -> AppEnvironment {
        AppEnvironment()
    }

    /// The graph previews and tests run on: same wiring, no simulated latency, so a canvas
    /// renders content instead of a skeleton.
    static func preview() -> AppEnvironment {
        AppEnvironment(marketService: FakeMarketService(latency: .zero))
    }
}
