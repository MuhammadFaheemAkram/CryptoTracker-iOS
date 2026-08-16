//
//  AppEnvironment.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftData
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
/// Phase 5  PortfolioRepository
/// Phase 6  SettingsStore  (currency + tick interval move here)
/// ```
@MainActor
@Observable
final class AppEnvironment {
    let router: Router

    // Data sources
    let marketService: MarketService
    let priceTicker: PriceTicker
    let modelContainer: ModelContainer

    // Repositories
    let marketRepository: MarketRepository
    let watchlistRepository: WatchlistRepository
    let portfolioRepository: PortfolioRepository

    // Use cases
    let loadMarket: LoadMarketUseCase
    let observeCoins: ObserveCoinsUseCase
    let observeQuotes: ObserveQuotesUseCase
    let observeWatchlist: ObserveWatchlistUseCase
    let toggleWatch: ToggleWatchUseCase
    let removeFromWatchlist: RemoveFromWatchlistUseCase
    let reorderWatchlist: ReorderWatchlistUseCase
    let observeHoldings: ObserveHoldingsUseCase
    let addHolding: AddHoldingUseCase
    let updateHolding: UpdateHoldingUseCase
    let removeHolding: RemoveHoldingUseCase

    init(
        marketService: MarketService = FakeMarketService(),
        priceTicker: PriceTicker = PriceTicker(),
        modelContainer: ModelContainer = PersistenceController.makeAppContainer(),
        router: Router = Router()
    ) {
        self.router = router
        self.marketService = marketService
        self.priceTicker = priceTicker
        self.modelContainer = modelContainer

        let marketRepository = DefaultMarketRepository(service: marketService, ticker: priceTicker)
        self.marketRepository = marketRepository

        let watchlistRepository = SwiftDataWatchlistRepository(container: modelContainer)
        self.watchlistRepository = watchlistRepository

        let portfolioRepository = SwiftDataPortfolioRepository(container: modelContainer)
        self.portfolioRepository = portfolioRepository

        self.loadMarket = LoadMarketUseCase(repository: marketRepository)
        self.observeCoins = ObserveCoinsUseCase(repository: marketRepository)
        self.observeQuotes = ObserveQuotesUseCase(repository: marketRepository)
        self.observeWatchlist = ObserveWatchlistUseCase(repository: watchlistRepository)
        self.toggleWatch = ToggleWatchUseCase(repository: watchlistRepository)
        self.removeFromWatchlist = RemoveFromWatchlistUseCase(repository: watchlistRepository)
        self.reorderWatchlist = ReorderWatchlistUseCase(repository: watchlistRepository)
        self.observeHoldings = ObserveHoldingsUseCase(repository: portfolioRepository)
        self.addHolding = AddHoldingUseCase(repository: portfolioRepository)
        self.updateHolding = UpdateHoldingUseCase(repository: portfolioRepository)
        self.removeHolding = RemoveHoldingUseCase(repository: portfolioRepository)
    }

    // MARK: - View models

    /// View models are made here rather than by the views themselves, so a screen receives
    /// its dependencies instead of reaching for them.
    func makeMarketViewModel() -> MarketViewModel {
        MarketViewModel(
            loadMarket: loadMarket,
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeWatchlist: observeWatchlist,
            toggleWatch: toggleWatch,
            repository: marketRepository
        )
    }

    func makeWatchlistViewModel() -> WatchlistViewModel {
        WatchlistViewModel(
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeWatchlist: observeWatchlist,
            removeFromWatchlist: removeFromWatchlist,
            reorderWatchlist: reorderWatchlist
        )
    }

    func makeCoinDetailViewModel(coinID: String) -> CoinDetailViewModel {
        CoinDetailViewModel(
            coinID: coinID,
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeWatchlist: observeWatchlist,
            toggleWatch: toggleWatch
        )
    }

    func makePortfolioViewModel() -> PortfolioViewModel {
        PortfolioViewModel(
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeHoldings: observeHoldings,
            removeHolding: removeHolding
        )
    }

    /// Builds the editor for whichever sheet was requested, resolving an edit's id to the
    /// holding it names. An id that no longer exists falls back to "add", which is the
    /// sensible outcome for an edit whose subject was deleted underneath it.
    func makeHoldingEditorViewModel(for sheet: SheetRoute) -> HoldingEditorViewModel {
        let mode: HoldingEditorViewModel.Mode
        switch sheet {
        case .addHolding(let coinID):
            mode = .add(coinID: coinID)
        case .editHolding(let id):
            mode = observeHoldings.holding(id: id).map { .edit($0) } ?? .add(coinID: nil)
        }

        return HoldingEditorViewModel(
            mode: mode,
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            addHolding: addHolding,
            updateHolding: updateHolding
        )
    }

    // MARK: - Lifecycle

    /// A timer that keeps firing in the background burns battery to compute prices nobody
    /// is looking at, so the market follows the scene phase.
    ///
    /// Nothing is lost by stopping: `PriceTicker` publishes through a `CurrentValueSubject`,
    /// so on return the current snapshot replays immediately and the next tick carries on
    /// from there.
    func resumeLiveUpdates() {
        marketRepository.startLiveUpdates()
    }

    func pauseLiveUpdates() {
        marketRepository.stopLiveUpdates()
    }

    /// Phase 6 calls this from the Settings picker.
    func setTickInterval(_ interval: TickInterval) {
        marketRepository.setInterval(interval)
    }

    // MARK: - Graphs

    /// The graph the shipping app runs on.
    static func live() -> AppEnvironment {
        AppEnvironment()
    }

    /// The graph previews and tests run on: no simulated latency so a canvas renders
    /// content instead of a skeleton, and an in-memory store so a preview never writes to
    /// the real watchlist.
    static func preview() -> AppEnvironment {
        AppEnvironment(
            marketService: FakeMarketService(latency: .zero),
            modelContainer: (try? PersistenceController.makeContainer(inMemory: true))
                ?? PersistenceController.makeAppContainer()
        )
    }
}
