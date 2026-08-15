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
/// The graph is intentionally thin in Phase 1: navigation only. Each later phase adds one
/// layer here and nowhere else:
///
/// ```text
/// Phase 2  MarketService + MarketRepository + LoadMarketUseCase
/// Phase 3  PriceTicker + ObserveQuotesUseCase
/// Phase 4  ModelContainer + WatchlistRepository
/// Phase 5  PortfolioRepository
/// Phase 6  SettingsStore
/// ```
@MainActor
@Observable
final class AppEnvironment {
    let router: Router

    init(router: Router = Router()) {
        self.router = router
    }

    /// The graph the shipping app runs on.
    static func live() -> AppEnvironment {
        AppEnvironment()
    }

    /// The graph previews and tests run on. Identical today; it becomes the seam for
    /// in-memory stores and deterministic fakes as soon as there is data to fake.
    static func preview() -> AppEnvironment {
        AppEnvironment()
    }
}
