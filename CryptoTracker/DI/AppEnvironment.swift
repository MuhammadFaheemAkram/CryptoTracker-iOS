//
//  AppEnvironment.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import SwiftData
import SwiftUI

/// The composition root.
///
/// One place builds the object graph — services, repositories, use cases, the price
/// ticker — and hands it to the view tree through `@Environment`. Nothing below this
/// point ever constructs its own dependency, which is what makes a screen swappable with
/// a fake in tests and previews.
///
/// Phase 7A puts the CryptoTracker API under it: the market, exchange rates and (signed in) the account.
///
/// ```text
/// APIClient ──▶ APIMarketService ──▶ DefaultMarketRepository ──▶ LoadMarket / ObserveCoins / ObserveQuotes
///    │                │          PriceTicker (polls quotes) ──┘
///    │                └──────▶ SwiftDataFxRepository ──▶ ObserveDisplayCurrency
///    └──────▶ APIAccountService ──▶ AuthRepository (sign in / up / out)
///                              └──▶ SyncEngine ◀── SwiftData watchlist + ledger, settings
/// ModelContainer ──▶ SwiftDataWatchlistRepository ──▶ watchlist use cases
///                └─▶ SwiftDataPortfolioRepository ──▶ portfolio (ledger) use cases
/// UserDefaults   ──▶ UserDefaultsSettingsStore    ──▶ settings use cases
/// ```
///
/// The initialiser's defaults are the SAFE ones (memory for the tokens, the account and the sync's book): a
/// test or a preview that forgets one can never read the real Keychain or sync a real account. `live()` passes
/// the real stores.
@MainActor
@Observable
final class AppEnvironment {
    let router: Router

    // Data sources
    let marketService: MarketService
    let accountService: AccountService
    let priceTicker: PriceTicker
    /// Phase 7B: the live connection behind the ticker (and the in-app alerts).
    let marketStream: MarketStream
    let modelContainer: ModelContainer
    let authSession: AuthSession

    // Repositories
    let marketRepository: MarketRepository
    let watchlistRepository: WatchlistRepository
    let portfolioRepository: PortfolioRepository
    let settingsRepository: SettingsRepository
    let fxRepository: FxRepository

    // Phase 7A: the account
    let syncEngine: SyncEngine
    let authRepository: AuthRepository

    // Phase 7B: price alerts
    let alertsRepository: AlertsRepository
    let alertCenter: AlertCenter
    let pushRegistrar: PushRegistrar

    // Use cases
    let loadMarket: LoadMarketUseCase
    let observeCoins: ObserveCoinsUseCase
    let observeQuotes: ObserveQuotesUseCase
    let observeWatchlist: ObserveWatchlistUseCase
    let toggleWatch: ToggleWatchUseCase
    let removeFromWatchlist: RemoveFromWatchlistUseCase
    let reorderWatchlist: ReorderWatchlistUseCase
    let observeTransactions: ObserveTransactionsUseCase
    let saveTransaction: SaveTransactionUseCase
    let deleteTransaction: DeleteTransactionUseCase
    let observeSettings: ObserveSettingsUseCase
    let observeDisplayCurrency: ObserveDisplayCurrencyUseCase
    let updateCurrency: UpdateCurrencyUseCase
    let updateInterval: UpdateIntervalUseCase
    let updateTheme: UpdateThemeUseCase

    /// The light/dark override, mirrored here so `RootView` can apply it without
    /// subscribing to settings itself.
    private(set) var appearance: AppearanceMode = .system

    private var cancellables = Set<AnyCancellable>()

    init(
        marketService: MarketService? = nil,
        accountService: AccountService? = nil,
        baseURL: URL = APIConfiguration.baseURL,
        tokenStore: TokenStore = InMemoryTokenStore(),
        accountStore: AccountStore = InMemoryAccountStore(),
        syncDefaults: UserDefaults? = nil,
        modelContainer: ModelContainer = PersistenceController.makeAppContainer(),
        settingsRepository: SettingsRepository = UserDefaultsSettingsStore(),
        streamConnector: StreamConnector? = nil,
        alertsService: AlertsService? = nil,
        router: Router = Router(),
        tickPublisher: @escaping PriceTicker.TickPublisherFactory = PriceTicker.timerTickPublisher
    ) {
        self.router = router
        self.modelContainer = modelContainer

        // Holdings saved before 7A become BUY transactions, once (see LegacyHoldingsMigration).
        do {
            try LegacyHoldingsMigration.run(in: modelContainer.mainContext)
        } catch {
            assertionFailure("Couldn't move the holdings into the ledger: \(error)")
        }

        let authSession = AuthSession(tokenStore: tokenStore, accountStore: accountStore)
        self.authSession = authSession
        let client = APIClient(baseURL: baseURL, authSession: authSession)
        let marketService = marketService ?? APIMarketService(client: client)
        self.marketService = marketService
        let accountService = accountService ?? APIAccountService(client: client)
        self.accountService = accountService

        // The stream comes from the same server as the REST calls. A fake market (previews, tests) has no stream
        // behind it, so it gets the silent connector unless a test brings its own.
        let connector = streamConnector
            ?? (marketService is APIMarketService ? URLSessionStreamConnector(baseURL: baseURL) : SilentStreamConnector())
        let marketStream = MarketStream(connector: connector, session: authSession, refresher: client)
        self.marketStream = marketStream

        let priceTicker = PriceTicker(
            stream: marketStream,
            fetch: { [marketService] in
                let answer = try await marketService.quotes()
                return (answer.seq, CoinMapper.quotes(from: answer))
            },
            tickPublisher: tickPublisher
        )
        self.priceTicker = priceTicker

        let marketRepository = DefaultMarketRepository(service: marketService, ticker: priceTicker)
        self.marketRepository = marketRepository

        let watchlistRepository = SwiftDataWatchlistRepository(container: modelContainer)
        self.watchlistRepository = watchlistRepository

        let portfolioRepository = SwiftDataPortfolioRepository(container: modelContainer)
        self.portfolioRepository = portfolioRepository

        self.settingsRepository = settingsRepository
        let fxRepository = SwiftDataFxRepository(container: modelContainer, service: marketService)
        self.fxRepository = fxRepository

        let syncEngine = SyncEngine(
            api: accountService,
            session: authSession,
            watchlist: watchlistRepository,
            portfolio: portfolioRepository,
            settings: settingsRepository,
            book: SyncBook(defaults: syncDefaults ?? UserDefaults(suiteName: "volatile-\(UUID().uuidString)")!)
        )
        self.syncEngine = syncEngine
        self.authRepository = AuthRepository(api: accountService, session: authSession, sync: syncEngine) {
            try watchlistRepository.clear()
            try portfolioRepository.clear()
        }
        // Phase 7B: alerts live on the server (online only); the stream brings the ones that fire while open.
        let resolvedAlertsService = alertsService ?? APIAlertsService(client: client)
        let alertsRepository = AlertsRepository(
            service: resolvedAlertsService,
            streamAlerts: marketStream.alerts,
            session: authSession
        )
        self.alertsRepository = alertsRepository
        self.alertCenter = AlertCenter(repository: alertsRepository, session: authSession, router: router)
        self.pushRegistrar = PushRegistrar(service: resolvedAlertsService, session: authSession)

        // Every change the person makes asks for a sync (debounced; nothing happens signed out).
        watchlistRepository.onLocalChange = { [weak syncEngine] in syncEngine?.requestSync() }
        portfolioRepository.onLocalChange = { [weak syncEngine] in syncEngine?.requestSync() }

        self.loadMarket = LoadMarketUseCase(repository: marketRepository)
        self.observeCoins = ObserveCoinsUseCase(repository: marketRepository)
        self.observeQuotes = ObserveQuotesUseCase(repository: marketRepository)
        self.observeWatchlist = ObserveWatchlistUseCase(repository: watchlistRepository)
        self.toggleWatch = ToggleWatchUseCase(repository: watchlistRepository)
        self.removeFromWatchlist = RemoveFromWatchlistUseCase(repository: watchlistRepository)
        self.reorderWatchlist = ReorderWatchlistUseCase(repository: watchlistRepository)
        self.observeTransactions = ObserveTransactionsUseCase(repository: portfolioRepository)
        self.saveTransaction = SaveTransactionUseCase(repository: portfolioRepository)
        self.deleteTransaction = DeleteTransactionUseCase(repository: portfolioRepository)
        self.observeSettings = ObserveSettingsUseCase(repository: settingsRepository)
        self.observeDisplayCurrency = ObserveDisplayCurrencyUseCase(settings: settingsRepository, fx: fxRepository)
        self.updateCurrency = UpdateCurrencyUseCase(repository: settingsRepository) { [weak syncEngine] field in
            syncEngine?.settingChanged(field)
        }
        self.updateInterval = UpdateIntervalUseCase(repository: settingsRepository)
        self.updateTheme = UpdateThemeUseCase(repository: settingsRepository) { [weak syncEngine] field in
            syncEngine?.settingChanged(field)
        }

        bindSettings()
        bindExchangeRates()
    }

    /// Phase 7A: the ledger's days → make sure each day's rates are stored, so every transaction converts at
    /// its own day's rate, offline, forever after.
    private func bindExchangeRates() {
        portfolioRepository.transactions
            .map { Set($0.map { $0.rateDay ?? PortfolioCalculator.utcDay($0.executedAt) }) }
            .removeDuplicates()
            .sink { [weak self] days in
                guard let self, !days.isEmpty else { return }
                Task { await self.fxRepository.ensureDays(days) }
            }
            .store(in: &cancellables)
    }

    /// The two settings that are not just formatting.
    ///
    /// Currency reaches the screens through their own pipelines; these two have no view to
    /// subscribe on their behalf, so the composition root does it. Doing it here rather
    /// than in the Settings screen means the interval still applies when the app relaunches
    /// straight into another tab.
    private func bindSettings() {
        settingsRepository.settings
            .map(\.tickInterval)
            .removeDuplicates()
            .sink { [weak self] interval in
                self?.marketRepository.setInterval(interval)
            }
            .store(in: &cancellables)

        settingsRepository.settings
            .map(\.appearance)
            .removeDuplicates()
            .sink { [weak self] appearance in
                self?.appearance = appearance
            }
            .store(in: &cancellables)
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
            observeCurrency: observeDisplayCurrency,
            toggleWatch: toggleWatch,
            repository: marketRepository
        )
    }

    func makeWatchlistViewModel() -> WatchlistViewModel {
        WatchlistViewModel(
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeWatchlist: observeWatchlist,
            observeCurrency: observeDisplayCurrency,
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
            observeCurrency: observeDisplayCurrency,
            observeTransactions: observeTransactions,
            toggleWatch: toggleWatch,
            repository: marketRepository,
            signedIn: { [authSession] in authSession.current.isSignedIn }
        )
    }

    func makePortfolioViewModel() -> PortfolioViewModel {
        PortfolioViewModel(
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeTransactions: observeTransactions,
            observeCurrency: observeDisplayCurrency
        )
    }

    func makeCoinHistoryViewModel(coinID: String) -> CoinHistoryViewModel {
        CoinHistoryViewModel(
            coinID: coinID,
            observeCoins: observeCoins,
            observeTransactions: observeTransactions,
            observeCurrency: observeDisplayCurrency,
            deleteTransaction: deleteTransaction
        )
    }

    /// Builds the editor for whichever sheet was requested, resolving an edit's id to the transaction it
    /// names. An id that no longer exists falls back to "add", which is the sensible outcome for an edit whose
    /// subject was deleted underneath it (by the sync, say).
    func makeTransactionEditorViewModel(for sheet: SheetRoute) -> TransactionEditorViewModel {
        let mode: TransactionEditorViewModel.Mode
        switch sheet {
        case .addTransaction(let coinID, let type):
            mode = .add(coinID: coinID, type: type)
        case .editTransaction(let id):
            mode = observeTransactions.transaction(id: id).map { .edit($0) } ?? .add(coinID: nil, type: .buy)
        case .signIn, .newAlert:
            mode = .add(coinID: nil, type: .buy)
        }

        return TransactionEditorViewModel(
            mode: mode,
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeTransactions: observeTransactions,
            observeCurrency: observeDisplayCurrency,
            saveTransaction: saveTransaction
        )
    }

    // Phase 7B

    func makeAlertsViewModel() -> AlertsViewModel {
        AlertsViewModel(repository: alertsRepository, observeCoins: observeCoins, session: authSession)
    }

    func makeAlertEditorViewModel(coinID: String?) -> AlertEditorViewModel {
        AlertEditorViewModel(
            coinID: coinID,
            repository: alertsRepository,
            observeCoins: observeCoins,
            observeQuotes: observeQuotes,
            observeCurrency: observeDisplayCurrency,
            onSaved: { [weak self] in self?.alertSaved() }
        )
    }

    func makeNotificationsViewModel() -> NotificationsViewModel {
        NotificationsViewModel(repository: alertsRepository, session: authSession)
    }

    /// After an alert is saved: the moment notification permission makes sense to the person (see PushCenter).
    private func alertSaved() {
        onAlertSaved?()
    }

    /// Set by the push layer (the app delegate), which owns notification permission.
    @ObservationIgnored var onAlertSaved: (() -> Void)?

    func makeSignInViewModel() -> SignInViewModel {
        SignInViewModel(auth: authRepository)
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
        // Phase 7A: today's rates, and anything saved while the app was away goes to the account.
        Task { await fxRepository.refreshLatest() }
        syncEngine.requestSync()
    }

    func pauseLiveUpdates() {
        marketRepository.stopLiveUpdates()
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(
            observeSettings: observeSettings,
            observeCurrency: observeDisplayCurrency,
            updateCurrency: updateCurrency,
            updateInterval: updateInterval,
            updateTheme: updateTheme,
            session: authSession,
            sync: syncEngine,
            auth: authRepository
        )
    }

    // MARK: - Graphs

    /// The graph the shipping app runs on: the API, the Keychain, the real defaults.
    static func live() -> AppEnvironment {
        AppEnvironment(
            tokenStore: KeychainTokenStore(),
            accountStore: UserDefaultsAccountStore(),
            syncDefaults: .standard
        )
    }

    /// The graph previews and tests run on: the bundled market with no simulated latency (so a canvas renders
    /// content instead of a skeleton), an in-memory store so a preview never writes to the real watchlist, and
    /// nobody signed in.
    static func preview() -> AppEnvironment {
        AppEnvironment(
            marketService: FakeMarketService(latency: .zero),
            accountService: OfflineAccountService(),
            modelContainer: (try? PersistenceController.makeContainer(inMemory: true))
                ?? PersistenceController.makeAppContainer(),
            // A preview that wrote to the real defaults would change the running app's
            // settings from the canvas.
            settingsRepository: UserDefaultsSettingsStore(
                defaults: UserDefaults(suiteName: "preview") ?? .standard
            )
        )
    }
}
