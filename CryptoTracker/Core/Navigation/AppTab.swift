//
//  AppTab.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The four roots of the app. Detail screens are never tab roots — they are pushed onto
/// the owning tab's stack as a `Route`.
enum AppTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case market
    case watchlist
    case portfolio
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .market: "Market"
        case .watchlist: "Watchlist"
        case .portfolio: "Portfolio"
        case .settings: "Settings"
        }
    }

    /// Filled variants: the tab bar renders SF Symbols filled on modern iOS whatever it
    /// is handed, so naming the filled symbol keeps the code and the pixels in agreement
    /// instead of carrying a selected/unselected pair the platform ignores.
    var symbolName: String {
        switch self {
        case .market: "chart.line.uptrend.xyaxis"
        case .watchlist: "star.fill"
        case .portfolio: "chart.pie.fill"
        case .settings: "gearshape.fill"
        }
    }
}
