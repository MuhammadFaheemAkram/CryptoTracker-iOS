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
    @Environment(Router.self) private var router

    var body: some View {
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

    @ViewBuilder
    private func root(for tab: AppTab) -> some View {
        switch tab {
        case .market: MarketView()
        case .watchlist: WatchlistView()
        case .portfolio: PortfolioView()
        case .settings: SettingsView()
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .coinDetail(let id): CoinDetailView(coinID: id)
        case .designSystem: DesignSystemGalleryView()
        }
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment.preview().router)
}
