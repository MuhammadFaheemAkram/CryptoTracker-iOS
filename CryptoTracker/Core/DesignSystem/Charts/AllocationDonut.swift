//
//  AllocationDonut.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Charts
import SwiftUI

/// The portfolio's allocation, as a donut.
///
/// Wedge colours come from `CoinGlyphPalette` — the same source as the coin avatars — so a
/// user can match a wedge to a row without reading the legend. A chart with its own
/// arbitrary palette would make the reader do that work twice.
///
/// A donut rather than a pie because the hole is useful: it holds the total, which is the
/// number people actually came for.
struct AllocationDonut: View {
    let slices: [AllocationSlice]
    var centerTitle: String?
    var centerSubtitle: String?

    var body: some View {
        Chart(slices) { slice in
            SectorMark(
                angle: .value("Value", slice.value.doubleValue),
                innerRadius: .ratio(0.66),
                angularInset: 1.5
            )
            .cornerRadius(4)
            .foregroundStyle(by: .value("Coin", slice.label))
        }
        .chartForegroundStyleScale(domain: slices.map(\.label), range: slices.map(color(for:)))
        .chartLegend(.hidden)
        .chartBackground { _ in
            VStack(spacing: 2) {
                if let centerTitle {
                    Text(centerTitle)
                        .font(Theme.Typography.priceLarge)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                        .animation(Theme.Motion.standard, value: centerTitle)
                }
                if let centerSubtitle {
                    Text(centerSubtitle)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .padding(.horizontal, Theme.Spacing.xxl)
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityDescription)
    }

    private func color(for slice: AllocationSlice) -> Color {
        // "Other" is not a coin, so it gets a neutral rather than a colour that would
        // suggest it is one.
        slice.id == "other"
            ? Theme.Colors.textTertiary
            : CoinGlyphPalette.entry(for: slice.id).start
    }

    private var accessibilityDescription: String {
        let parts = slices.map { "\($0.label) \(PercentFormatter.plain($0.percentage, fractionDigits: 0))" }
        return "Allocation: " + parts.joined(separator: ", ")
    }
}

/// The wedge key, listed under the chart.
///
/// A legend beside a donut squeezes both; underneath, each entry gets a full row and can
/// carry the percentage as well as the name.
struct AllocationLegend: View {
    let slices: [AllocationSlice]

    private var columns: [GridItem] {
        [GridItem(.flexible(), spacing: Theme.Spacing.md), GridItem(.flexible())]
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.sm) {
            ForEach(slices) { slice in
                HStack(spacing: Theme.Spacing.sm) {
                    Circle()
                        .fill(
                            slice.id == "other"
                                ? Theme.Colors.textTertiary
                                : CoinGlyphPalette.entry(for: slice.id).start
                        )
                        .frame(width: 8, height: 8)

                    Text(slice.label)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: Theme.Spacing.xs)

                    Text(PercentFormatter.plain(slice.percentage, fractionDigits: 1))
                        .font(Theme.Typography.priceSmall)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

#Preview("Allocation donut") {
    let slices = [
        AllocationSlice(id: "bitcoin", label: "BTC", value: 12_000, percentage: 52.1),
        AllocationSlice(id: "ethereum", label: "ETH", value: 6_500, percentage: 28.2),
        AllocationSlice(id: "solana", label: "SOL", value: 3_000, percentage: 13.0),
        AllocationSlice(id: "other", label: "Other", value: 1_540, percentage: 6.7)
    ]

    return VStack(spacing: Theme.Spacing.lg) {
        AllocationDonut(
            slices: slices,
            centerTitle: "$23,040",
            centerSubtitle: "Total value"
        )
        .frame(height: 220)

        AllocationLegend(slices: slices)
    }
    .padding(Theme.Spacing.lg)
    .ctCard()
    .padding(Theme.Spacing.lg)
    .frame(maxHeight: .infinity, alignment: .top)
    .screenBackground()
}
