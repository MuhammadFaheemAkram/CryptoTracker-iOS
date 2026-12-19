//
//  RootView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The app shell: four tabs, each with its own `NavigationStack` driven by the router.
///
/// Destinations are resolved in exactly one place. A screen that wants to open a coin
/// calls `router.showCoin(id:)` and never learns which view renders it.
struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        tabs
            // One override for the whole app. `nil` means "follow the system", which is
            // what `preferredColorScheme` already expects — the absence of an override
            // rather than a third case to handle.
            .preferredColorScheme(environment.appearance.colorScheme)
            // Phase 7B: an alert that fires while the app is open, on top of whatever screen is showing.
            .overlay(alignment: .top) {
                AlertBannerView(center: environment.alertCenter)
            }
            .sheet(item: sheetBinding) { sheet in
                // Presented from the root rather than from Portfolio, so "Add to portfolio"
                // works from Coin Detail on any tab without each screen owning a copy.
                switch sheet {
                case .signIn:
                    SignInView(model: environment.makeSignInViewModel(), onFinish: { router.dismissSheet() })
                case .newAlert(let coinID):
                    AlertEditorView(model: environment.makeAlertEditorViewModel(coinID: coinID), onFinish: { router.dismissSheet() })
                case .addTransaction, .editTransaction:
                    TransactionEditorView(
                        model: environment.makeTransactionEditorViewModel(for: sheet),
                        onFinish: { router.dismissSheet() }
                    )
                }
            }
    }

    private var sheetBinding: Binding<SheetRoute?> {
        Binding(
            get: { router.presentedSheet },
            set: { router.presentedSheet = $0 }
        )
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            ForEach(AppTab.allCases) { tab in
                NavigationStack(path: router.path(for: tab)) {
                    root(for: tab)
                        .navigationDestination(for: Route.self, destination: destination)
                }
                .tabItem { Label(tab.title, systemImage: tab.symbolName) }
                .tag(tab)
            }
        }
        .tint(Theme.Colors.accent)
        .onChange(of: scenePhase) { _, phase in
            // The market follows the app. A timer that keeps ticking in the background
            // spends battery computing prices nobody can see, and the `CurrentValueSubject`
            // replays the latest snapshot the moment the user returns.
            switch phase {
            case .active:
                environment.resumeLiveUpdates()
                // Phase 7B: the server learns where this person is (at most once a day; quiet on failure),
                // and the bell catches up on alerts that fired while the app was away.
                Task {
                    await environment.pushRegistrar.registerIfNeeded()
                    await environment.alertsRepository.refreshUnreadQuietly()
                }
            case .inactive, .background:
                environment.pauseLiveUpdates()
            @unknown default:
                break
            }
        }
    }

    /// Routing tab taps through the router rather than binding `selectedTab` directly
    /// gives us the standard iOS behaviour: tapping the tab you are already on pops that
    /// tab back to its root.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { router.selectedTab },
            set: { router.select($0) }
        )
    }

    /// Tab roots are built from the composition root, so a screen never reaches for its
    /// own dependencies. The view models are held in each screen's `@State`, so the
    /// instance created on a later body pass is discarded rather than replacing the live
    /// one — tab switches keep their loaded content.
    @ViewBuilder
    private func root(for tab: AppTab) -> some View {
        switch tab {
        case .market: MarketView(model: environment.makeMarketViewModel(), alertCenter: environment.alertCenter)
        case .watchlist: WatchlistView(model: environment.makeWatchlistViewModel())
        case .portfolio: PortfolioView(model: environment.makePortfolioViewModel())
        case .settings: SettingsView(model: environment.makeSettingsViewModel())
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .coinDetail(let id):
            // A fresh view model per push: the live chart accumulates ticks from the moment
            // the screen opens, and reusing one would show the previous coin's history.
            CoinDetailView(model: environment.makeCoinDetailViewModel(coinID: id))
                .id(id)
        case .coinHistory(let id):
            CoinHistoryView(model: environment.makeCoinHistoryViewModel(coinID: id))
                .id(id)
        case .designSystem:
            DesignSystemGalleryView()
        case .priceAlerts:
            AlertsView(model: environment.makeAlertsViewModel())
        case .notifications:
            NotificationsView(model: environment.makeNotificationsViewModel())
        }
    }
}

#Preview {
    let environment = AppEnvironment.preview()
    return RootView()
        .environment(environment)
        .environment(environment.router)
}
