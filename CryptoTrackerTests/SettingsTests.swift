//
//  SettingsTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 17/08/2026.
//

import Combine
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import CryptoTracker

/// Every test builds its own `UserDefaults` suite and removes it afterwards, so nothing
/// leaks into the simulator's shared defaults — or into another test.
@Suite("Settings store", .serialized)
@MainActor
struct UserDefaultsSettingsStoreTests {

    private func makeStore() -> (UserDefaultsSettingsStore, UserDefaults, String) {
        let name = "settings-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (UserDefaultsSettingsStore(defaults: defaults), defaults, name)
    }

    private func cleanUp(_ name: String) {
        UserDefaults.standard.removePersistentDomain(forName: name)
    }

    @Test("A fresh install starts on the defaults")
    func startsOnDefaults() {
        let (store, _, name) = makeStore()
        defer { cleanUp(name) }

        #expect(store.current == .default)
        #expect(store.current.currency == .usd)
        #expect(store.current.tickInterval == .standard)
        #expect(store.current.appearance == .system)
    }

    @Test("Each setting round-trips through UserDefaults")
    func settingsPersist() {
        let (store, defaults, name) = makeStore()
        defer { cleanUp(name) }

        store.setCurrency(.gbp)
        store.setTickInterval(.fast)
        store.setAppearance(.dark)

        let reopened = UserDefaultsSettingsStore(defaults: defaults)
        #expect(reopened.current.currency == .gbp)
        #expect(reopened.current.tickInterval == .fast)
        #expect(reopened.current.appearance == .dark)
    }

    @Test("The publisher replays and emits on every change")
    func publisherEmits() {
        let (store, _, name) = makeStore()
        defer { cleanUp(name) }

        let probe = PublisherProbe(store.settings)
        #expect(probe.count == 1)

        store.setCurrency(.eur)
        store.setAppearance(.light)

        #expect(probe.count == 3)
        #expect(probe.last?.currency == .eur)
        #expect(probe.last?.appearance == .light)
    }

    @Test("Re-selecting the value you are already on does not republish")
    func noOpWritesAreIgnored() {
        // Otherwise picking the current option would restart the ticker and re-derive four
        // screens for nothing.
        let (store, _, name) = makeStore()
        defer { cleanUp(name) }

        let probe = PublisherProbe(store.settings)
        store.setCurrency(.usd)          // already USD
        store.setTickInterval(.standard) // already standard

        #expect(probe.count == 1)
    }

    @Test("A value written by a newer build falls back instead of crashing")
    func unknownStoredValuesFallBack() {
        // UserDefaults is user-writable storage. Treating it as trusted input is how apps
        // fail to launch after someone installs a beta and downgrades.
        let name = "settings-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { cleanUp(name) }

        defaults.set("dogecoin-standard", forKey: UserDefaultsSettingsStore.Key.currency)
        defaults.set("hyperspeed", forKey: UserDefaultsSettingsStore.Key.tickInterval)

        let store = UserDefaultsSettingsStore(defaults: defaults)
        #expect(store.current.currency == .usd)
        #expect(store.current.tickInterval == .standard)
    }

    @Test("Two stores over one suite agree")
    func storesShareTheSuite() {
        let (store, defaults, name) = makeStore()
        defer { cleanUp(name) }

        store.setCurrency(.jpy)
        #expect(UserDefaultsSettingsStore(defaults: defaults).current.currency == .jpy)
    }
}

@Suite("Settings view model", .serialized)
@MainActor
struct SettingsViewModelTests {

    private func makeViewModel() -> (SettingsViewModel, UserDefaultsSettingsStore, String) {
        let name = "settings-vm-\(UUID().uuidString)"
        let store = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: name)!)
        // Phase 7A: the screen also shows the account and the sync, so it comes from the composition root,
        // whose defaults keep tokens and the account in memory (nothing touches the Keychain).
        let environment = AppEnvironment(
            marketService: FakeMarketService(latency: .zero),
            modelContainer: try! PersistenceController.makeContainer(inMemory: true),
            settingsRepository: store
        )
        return (environment.makeSettingsViewModel(), store, name)
    }

    @Test("Reads the current settings on creation")
    func readsCurrent() {
        let (model, _, name) = makeViewModel()
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        #expect(model.currency == .usd)
        #expect(model.appearance == .system)
        #expect(model.session == .guest)
    }

    @Test("Setting a picker writes through to the store")
    func writesThrough() async {
        let (model, store, name) = makeViewModel()
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        model.currency = .eur
        model.tickInterval = .relaxed
        model.appearance = .dark

        #expect(store.current.currency == .eur)
        #expect(store.current.tickInterval == .relaxed)
        #expect(store.current.appearance == .dark)

        // …and reads back what was actually persisted, rather than trusting the write.
        #expect(await waitUntil { model.currency == .eur && model.appearance == .dark })
    }

    @Test("A change made elsewhere reaches the screen")
    func externalChangeReachesTheScreen() async {
        let (model, store, name) = makeViewModel()
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        store.setCurrency(.gbp)

        #expect(await waitUntil { model.currency == .gbp })
    }
}

@Suite("Appearance mapping")
struct AppearanceModeTests {

    @Test("System means no override, which is what preferredColorScheme expects")
    func systemIsNil() {
        #expect(AppearanceMode.system.colorScheme == nil)
        #expect(AppearanceMode.light.colorScheme == .light)
        #expect(AppearanceMode.dark.colorScheme == .dark)
    }

    @Test("Every mode has a title and a symbol")
    func presentationIsExhaustive() {
        for mode in AppearanceMode.allCases {
            #expect(!mode.title.isEmpty)
            #expect(!mode.symbolName.isEmpty)
        }
    }
}

@Suite("Tick interval")
struct TickIntervalTests {

    @Test("Only paused has no schedule")
    func pausedHasNoSeconds() {
        #expect(TickInterval.fast.seconds == 1)
        #expect(TickInterval.standard.seconds == 2)
        #expect(TickInterval.relaxed.seconds == 5)
        #expect(TickInterval.paused.seconds == nil)
        #expect(!TickInterval.paused.isRunning)
    }
}

/// Settings changing what the rest of the app shows, end to end.
@Suite("Settings drive the app", .serialized)
@MainActor
struct SettingsIntegrationTests {

    private func makeEnvironment() throws -> (AppEnvironment, StubMarketRepository, String) {
        let name = "settings-integration-\(UUID().uuidString)"
        let container = try PersistenceController.makeContainer(inMemory: true)
        let settings = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: name)!)
        let environment = AppEnvironment(
            marketService: FakeMarketService(latency: .zero),
            modelContainer: container,
            settingsRepository: settings
        )
        return (environment, StubMarketRepository(), name)
    }

    @Test("Changing the currency reformats the market without a reload")
    func currencyReachesTheMarket() async throws {
        let name = "settings-market-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        let container = try PersistenceController.makeContainer(inMemory: true)
        let settings = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: name)!)
        let market = StubMarketRepository()
        let watchlist = SwiftDataWatchlistRepository(container: container)

        let model = MarketViewModel(
            loadMarket: LoadMarketUseCase(repository: market),
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeWatchlist: ObserveWatchlistUseCase(repository: watchlist),
            observeCurrency: makeCurrencyUseCase(settings: settings),
            toggleWatch: ToggleWatchUseCase(repository: watchlist),
            repository: market,
            debounceInterval: .zero
        )

        await model.load()
        #expect(await waitUntil { !model.state.rows.isEmpty })
        #expect(model.state.rows.first?.priceText.contains("$") == true)

        settings.setCurrency(.gbp)

        #expect(await waitUntil { model.state.rows.first?.priceText.contains("£") == true })
        #expect(model.currency.currency == .gbp)
        // Reformatted, not re-fetched.
        #expect(market.startCount == 1)
    }

    @Test("Changing the interval restarts the ticker at the new cadence")
    func intervalReachesTheTicker() async throws {
        let (environment, _, name) = try makeEnvironment()
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        #expect(environment.priceTicker.interval == .standard)

        environment.updateInterval.execute(.fast)
        #expect(await waitUntil { environment.priceTicker.interval == .fast })

        environment.updateInterval.execute(.paused)
        #expect(await waitUntil { !environment.priceTicker.isRunning })
    }

    @Test("A paused market stays paused across a background and return")
    func pausedSurvivesSceneChanges() async throws {
        let (environment, _, name) = try makeEnvironment()
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        environment.updateInterval.execute(.paused)
        #expect(await waitUntil { environment.priceTicker.interval == .paused })

        environment.pauseLiveUpdates()
        environment.resumeLiveUpdates()

        // Returning to the foreground must not override the user's choice.
        #expect(!environment.priceTicker.isRunning)
    }

    @Test("Appearance reaches the composition root, which is what the root view reads")
    func appearanceReachesTheRoot() async throws {
        let (environment, _, name) = try makeEnvironment()
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        #expect(environment.appearance == .system)

        environment.updateTheme.execute(.dark)
        #expect(await waitUntil { environment.appearance == .dark })
    }

    @Test("A stored currency is applied at launch, before anything renders")
    func storedCurrencyAppliesAtLaunch() throws {
        let name = "settings-launch-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        let defaults = UserDefaults(suiteName: name)!
        UserDefaultsSettingsStore(defaults: defaults).setCurrency(.jpy)

        // Phase 7A: yen are shown only once a yen rate is known, so the store already holds one (as it
        // would after any earlier launch).
        let container = try PersistenceController.makeContainer(inMemory: true)
        container.mainContext.insert(FxRateRecord(day: "2026-12-11", currency: "JPY", rate: 150))
        try container.mainContext.save()
        let environment = AppEnvironment(
            marketService: FakeMarketService(latency: .zero),
            modelContainer: container,
            settingsRepository: UserDefaultsSettingsStore(defaults: defaults)
        )

        // Not after a subscription arrives — the view model seeds itself from `current`, so
        // the first frame is already right.
        #expect(environment.makeMarketViewModel().currency.currency == .jpy)
        #expect(environment.makePortfolioViewModel().currency.currency == .jpy)
    }
}
