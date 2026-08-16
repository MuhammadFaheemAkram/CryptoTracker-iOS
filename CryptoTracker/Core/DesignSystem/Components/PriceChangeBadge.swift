//
//  PriceChangeBadge.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// The green/red pill that carries a 24h change percentage.
///
/// Colour alone never conveys the direction — an arrow glyph rides along with it, and the
/// accessibility label spells out "up 2.4 percent" for VoiceOver.
struct PriceChangeBadge: View {

    enum Style: Sendable {
        /// Tinted capsule — used in lists and headers.
        case filled
        /// Text only — used where the surrounding card already carries the tint.
        case plain
    }

    let percent: Double
    var style: Style = .filled
    var showsArrow: Bool = true

    /// Derived from the value *as rendered*. A change of -0.0004 % displays as `0.00%`, and
    /// pairing that with a red down arrow tells the user two contradictory things.
    private var direction: PriceDirection {
        .from(percentChange: PercentFormatter.rounded(percent))
    }

    var body: some View {
        HStack(spacing: 2) {
            // No glyph for a flat change: the `minus` symbol reads as a stray dash next
            // to "0.00%" rather than as information.
            if showsArrow, direction != .flat {
                Image(systemName: direction.symbolName)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(PercentFormatter.signed(percent))
                .font(Theme.Typography.priceSmall)
        }
        .foregroundStyle(direction.tint)
        .padding(.horizontal, style == .filled ? Theme.Spacing.sm : 0)
        .padding(.vertical, style == .filled ? 3 : 0)
        .background {
            if style == .filled {
                Capsule(style: .continuous).fill(direction.softTint)
            }
        }
        .contentTransition(.numericText())
        .animation(Theme.Motion.standard, value: percent)
        .accessibilityElement()
        .accessibilityLabel("\(direction.accessibilityWord) \(PercentFormatter.plain(abs(percent))) in 24 hours")
    }
}

#Preview("Change badges") {
    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
        HStack(spacing: Theme.Spacing.md) {
            PriceChangeBadge(percent: 4.82)
            PriceChangeBadge(percent: -2.31)
            PriceChangeBadge(percent: 0)
        }
        HStack(spacing: Theme.Spacing.md) {
            PriceChangeBadge(percent: 12.04, style: .plain)
            PriceChangeBadge(percent: -0.44, style: .plain)
        }
    }
    .padding(Theme.Spacing.xl)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .screenBackground()
}
