//
//  Currency.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// The fiat currencies prices can be shown in.
///
/// Only the code travels with the value — the symbol, grouping and decimal separator all
/// come from the user's locale via `FormatStyle`, so `.gbp` renders as `£1,250.50` for a
/// British user and `1.250,50 £` for a German one without a second table here.
enum Currency: String, CaseIterable, Identifiable, Sendable {
    case usd
    case eur
    case gbp
    case jpy

    var id: String { rawValue }

    /// ISO 4217 code handed to the currency format style.
    var code: String { rawValue.uppercased() }

    /// Phase 7A: the API's code ("EUR") back to a case; nil for one this app doesn't offer.
    static func from(code: String) -> Currency? {
        Currency(rawValue: code.lowercased())
    }

    var displayName: String {
        switch self {
        case .usd: "US Dollar"
        case .eur: "Euro"
        case .gbp: "British Pound"
        case .jpy: "Japanese Yen"
        }
    }

    /// Shown in the settings picker alongside the name.
    var flag: String {
        switch self {
        case .usd: "🇺🇸"
        case .eur: "🇪🇺"
        case .gbp: "🇬🇧"
        case .jpy: "🇯🇵"
        }
    }
}
