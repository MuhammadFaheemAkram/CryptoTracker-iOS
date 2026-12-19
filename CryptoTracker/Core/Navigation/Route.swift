//
//  Route.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Every push destination in the app, as data.
///
/// `NavigationStack` is driven by an array of these rather than by `NavigationLink`s that
/// carry views: the stack becomes inspectable state a view model or a test can assert on,
/// and a destination can be reached from anywhere without the source knowing how the
/// screen is built.
enum Route: Hashable, Sendable {
    /// Coin detail — pushed from Market, Watchlist and Portfolio alike.
    case coinDetail(id: String)
    /// Phase 7A: one coin's transactions, from the portfolio.
    case coinHistory(id: String)
    /// The in-app design-system gallery, reachable from Settings.
    case designSystem
    /// Phase 7B: the signed-in person's price alerts (Settings).
    case priceAlerts
    /// Phase 7B: alerts that fired (the Market's bell, Settings).
    case notifications
}
