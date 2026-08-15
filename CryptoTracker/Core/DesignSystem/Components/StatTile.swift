//
//  StatTile.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// A labelled figure — market cap, 24h volume, circulating supply, portfolio totals.
///
/// Sized to sit in a two-column grid; the value uses monospaced digits so a live-updating
/// tile never reflows its neighbours.
struct StatTile: View {
    let label: String
    let value: String
    var caption: String?
    var valueColor: Color = Theme.Colors.textPrimary
    var symbolName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                if let symbolName {
                    Image(systemName: symbolName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                Text(label.uppercased())
                    .font(Theme.Typography.caption2)
                    .kerning(0.6)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }

            Text(value)
                .font(Theme.Typography.priceLarge)
                .foregroundStyle(valueColor)
                .contentTransition(.numericText())
                .animation(Theme.Motion.standard, value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            if let caption {
                Text(caption)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .ctCard(padding: Theme.Spacing.md, cornerRadius: Theme.Radius.md, showsShadow: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

#Preview("Stat tiles") {
    LazyVGrid(
        columns: [GridItem(.flexible(), spacing: Theme.Spacing.md), GridItem(.flexible())],
        spacing: Theme.Spacing.md
    ) {
        StatTile(label: "Market cap", value: "$1.32T", symbolName: "chart.pie.fill")
        StatTile(label: "24h volume", value: "$48.20B", symbolName: "arrow.left.arrow.right")
        StatTile(label: "Circulating", value: "19.7M BTC", caption: "of 21M total")
        StatTile(label: "Total P/L", value: "+$1,204.30", valueColor: Theme.Colors.positive, symbolName: "arrow.up.right")
    }
    .padding(Theme.Spacing.xl)
    .frame(maxHeight: .infinity, alignment: .top)
    .screenBackground()
}
