//
//  ChartRange.swift
//  CryptoTracker
//
//  Phase 7A: the chart's ranges come from the API.
//

import Foundation

/// Which slice of history the chart is showing.
///
/// Before 7A there were two: the ticks collected since the screen opened, and the seed's 7-day sparkline.
/// Now each range is the server's chart (`GET /market/coins/{id}/chart?range=`), closed buckets only, with the
/// live price appended after the last one (the contract's advice: the last bucket is up to one bucket old).
enum ChartRange: String, CaseIterable, Identifiable, Sendable {
    /// The last hour, minute by minute, plus every tick since the screen opened.
    case live
    case day
    case week
    case month
    case year

    var id: String { rawValue }

    var title: String {
        switch self {
        case .live: "Live"
        case .day: "1D"
        case .week: "7D"
        case .month: "1M"
        case .year: "1Y"
        }
    }

    /// The `range` query value. Upper case: `1d` is a 422.
    var apiValue: String {
        switch self {
        case .live: "LIVE"
        case .day: "1D"
        case .week: "7D"
        case .month: "1M"
        case .year: "1Y"
        }
    }

    /// How far back it reaches.
    var seconds: TimeInterval {
        switch self {
        case .live: 3600
        case .day: 24 * 3600
        case .week: 7 * 24 * 3600
        case .month: 30 * 24 * 3600
        case .year: 365 * 24 * 3600
        }
    }

    /// The axis label's format: minutes for an hour, days for a month.
    var axisFormat: Date.FormatStyle {
        switch self {
        case .live, .day: .dateTime.hour().minute()
        case .week, .month: .dateTime.month(.abbreviated).day()
        case .year: .dateTime.month(.abbreviated).year(.twoDigits)
        }
    }
}
