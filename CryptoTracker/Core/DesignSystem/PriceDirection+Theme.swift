//
//  PriceDirection+Theme.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Presentation mapping for a market fact. Keeping it in the design system means the
/// domain enum stays free of SwiftUI, and a rebrand touches this file only.
extension PriceDirection {

    /// Foreground tint for text and glyphs.
    var tint: Color {
        switch self {
        case .up: Theme.Colors.positive
        case .down: Theme.Colors.negative
        case .flat: Theme.Colors.textSecondary
        }
    }

    /// Background wash used for the price-flash highlight and badges.
    var softTint: Color {
        switch self {
        case .up: Theme.Colors.positiveSoft
        case .down: Theme.Colors.negativeSoft
        case .flat: Theme.Colors.surfaceMuted
        }
    }

    /// Arrow shown next to a change percentage.
    var symbolName: String {
        switch self {
        case .up: "arrow.up.right"
        case .down: "arrow.down.right"
        case .flat: "minus"
        }
    }

    /// Spoken description for VoiceOver, e.g. "up 2.4 percent".
    var accessibilityWord: String {
        switch self {
        case .up: "up"
        case .down: "down"
        case .flat: "unchanged"
        }
    }

    /// Convenience for percentage-driven UI where no previous price is available.
    static func from(percentChange: Double) -> PriceDirection {
        if percentChange > 0 { return .up }
        if percentChange < 0 { return .down }
        return .flat
    }
}
