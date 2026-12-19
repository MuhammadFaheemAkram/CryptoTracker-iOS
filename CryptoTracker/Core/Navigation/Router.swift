//
//  Router.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Owns navigation state for the whole app.
///
/// Each tab keeps its own stack, which is what makes tab switching feel native: leaving
/// Market half-way into a coin and coming back later restores exactly where you were.
/// A single shared path would flatten all four tabs into one history.
///
/// `@MainActor` because navigation is UI state, `@Observable` so SwiftUI re-renders only
/// the stack whose array actually changed.
@MainActor
@Observable
final class Router {
    var selectedTab: AppTab = .market

    var marketPath: [Route] = []
    var watchlistPath: [Route] = []
    var portfolioPath: [Route] = []
    var settingsPath: [Route] = []

    /// The presented modal, if any.
    ///
    /// One optional rather than a boolean per sheet: two sheets cannot be presented at
    /// once, and modelling it this way means the app cannot try.
    var presentedSheet: SheetRoute?

    init(selectedTab: AppTab = .market) {
        self.selectedTab = selectedTab
    }

    // MARK: - Stack access

    subscript(tab: AppTab) -> [Route] {
        get {
            switch tab {
            case .market: marketPath
            case .watchlist: watchlistPath
            case .portfolio: portfolioPath
            case .settings: settingsPath
            }
        }
        set {
            switch tab {
            case .market: marketPath = newValue
            case .watchlist: watchlistPath = newValue
            case .portfolio: portfolioPath = newValue
            case .settings: settingsPath = newValue
            }
        }
    }

    /// Binding handed to `NavigationStack(path:)`.
    ///
    /// A subscript cannot be projected through `@Bindable`, so the router vends the
    /// binding itself — which also keeps `RootView` free of a four-way switch.
    func path(for tab: AppTab) -> Binding<[Route]> {
        Binding(
            get: { [weak self] in self?[tab] ?? [] },
            set: { [weak self] newValue in self?[tab] = newValue }
        )
    }

    // MARK: - Intents

    /// Pushes onto a specific tab's stack, defaulting to whichever tab is on screen.
    func push(_ route: Route, in tab: AppTab? = nil) {
        let target = tab ?? selectedTab
        self[target].append(route)
    }

    /// Switches tab *and* pushes — used for cross-tab jumps such as "open this coin from
    /// the portfolio".
    func navigate(to route: Route, in tab: AppTab) {
        selectedTab = tab
        self[tab].append(route)
    }

    @discardableResult
    func pop(in tab: AppTab? = nil) -> Route? {
        let target = tab ?? selectedTab
        guard !self[target].isEmpty else { return nil }
        return self[target].removeLast()
    }

    func popToRoot(in tab: AppTab? = nil) {
        let target = tab ?? selectedTab
        self[target].removeAll()
    }

    /// Tapping the tab of the screen you are already on pops that tab to its root — the
    /// standard iOS gesture users expect from a tab bar.
    func select(_ tab: AppTab) {
        if selectedTab == tab {
            popToRoot(in: tab)
        } else {
            selectedTab = tab
        }
    }

    /// Convenience for the most common destination in the app.
    func showCoin(id: String, in tab: AppTab? = nil) {
        push(.coinDetail(id: id), in: tab)
    }

    /// Phase 7B: a banner's "View" or a push tap. On the tab that's open, unless that coin is already on top:
    /// pushing a second copy of the same screen would make Back look broken (found on Android, where a push
    /// for the open coin stacked another one). A sheet in the way is closed first.
    func openCoinFromAlert(_ coinID: String) {
        presentedSheet = nil
        if self[selectedTab].last == .coinDetail(id: coinID) { return }
        push(.coinDetail(id: coinID))
    }

    // MARK: - Sheets

    func present(_ sheet: SheetRoute) {
        presentedSheet = sheet
    }

    func dismissSheet() {
        presentedSheet = nil
    }
}
