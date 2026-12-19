//
//  AppSettings.swift
//  CryptoTracker
//
//  Created by BitFuse on 17/08/2026.
//

import Foundation

/// How the app follows the system's light/dark setting, or overrides it.
enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Phase 7A: the API spells it Android's way ("SYSTEM").
    var apiName: String { rawValue.uppercased() }

    init?(apiName: String) {
        self.init(rawValue: apiName.lowercased())
    }

    var symbolName: String {
        switch self {
        case .system: "iphone"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }
}

/// Every user preference, as one value.
///
/// One struct rather than three independent publishers, because the pipelines that consume
/// them want a single input: a screen listening for "the settings changed" cannot miss an
/// update by subscribing to two out of three.
struct AppSettings: Sendable, Equatable {
    var currency: Currency
    var tickInterval: TickInterval
    var appearance: AppearanceMode

    static let `default` = AppSettings(
        currency: .usd,
        tickInterval: .standard,
        appearance: .system
    )
}
