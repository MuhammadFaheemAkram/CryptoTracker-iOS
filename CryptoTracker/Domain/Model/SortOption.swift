//
//  SortOption.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// How the market list is ordered.
///
/// Each option carries one natural direction rather than a separate ascending/descending
/// toggle: nobody wants to see the cheapest coins or the day's biggest losers first, and a
/// second control for an order nobody picks is a worse trade than the flexibility is
/// worth.
enum SortOption: String, CaseIterable, Identifiable, Sendable {
    /// Market-cap rank, ascending — the conventional default.
    case rank
    /// Price, highest first.
    case price
    /// 24h change, biggest gainers first.
    case change24h
    /// Name, A→Z.
    case name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rank: "Market cap rank"
        case .price: "Price"
        case .change24h: "24h change"
        case .name: "Name"
        }
    }

    /// Shortened for the toolbar, where the full title does not fit.
    var shortTitle: String {
        switch self {
        case .rank: "Rank"
        case .price: "Price"
        case .change24h: "24h"
        case .name: "Name"
        }
    }

    var symbolName: String {
        switch self {
        case .rank: "number"
        case .price: "dollarsign.circle"
        case .change24h: "chart.line.uptrend.xyaxis"
        case .name: "textformat.abc"
        }
    }
}
