//
//  CoinRow.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Everything a market row needs to draw itself.
///
/// Deliberately a *display* model, not the domain `MarketCoin`: prices arrive as
/// pre-formatted strings so the row never has to know about currencies or locales, and
/// the design system stays testable in isolation. Phase 2 adds the mapper that turns a
/// `MarketCoin` into one of these.
struct CoinRowModel: Identifiable, Equatable, Sendable {
    let id: String
    let rank: Int
    let symbol: String
    let name: String
    let priceText: String
    let changePercent: Double
    let sparkline: [Double]
    let direction: PriceDirection
    let isWatched: Bool

    init(
        id: String,
        rank: Int,
        symbol: String,
        name: String,
        priceText: String,
        changePercent: Double,
        sparkline: [Double] = [],
        direction: PriceDirection = .flat,
        isWatched: Bool = false
    ) {
        self.id = id
        self.rank = rank
        self.symbol = symbol
        self.name = name
        self.priceText = priceText
        self.changePercent = changePercent
        self.sparkline = sparkline
        self.direction = direction
        self.isWatched = isWatched
    }
}

/// One coin in the Market or Watchlist list.
///
/// Passing `onToggleWatch` opts the row into showing a star; the Watchlist reuses the same
/// row without one. The star stays a separate accessibility element so VoiceOver can
/// reach it independently of the row's navigation action.
struct CoinRow: View {
    let model: CoinRowModel
    var showsRank: Bool = true
    var showsSparkline: Bool = true
    var onToggleWatch: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The sparkline is the first thing to go when text grows — it is decorative, and its
    /// points are better spent on the name and price. Prices are the widest element in
    /// the row and get wider still in locales that render USD as `US$`, so this gives way
    /// well before the accessibility sizes.
    private var sparklineVisible: Bool {
        showsSparkline && !model.sparkline.isEmpty && dynamicTypeSize <= .xLarge
    }

    private var trendTint: Color {
        PriceDirection.from(percentChange: model.changePercent).tint
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            info
                .accessibilityElement(children: .combine)
                .accessibilityLabel(accessibilityLabel)

            if let onToggleWatch {
                watchButton(action: onToggleWatch)
            }
        }
        .padding(.vertical, Theme.Spacing.sm)
        .frame(minHeight: Theme.Size.rowMinHeight)
        .contentShape(Rectangle())
    }

    private var info: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if showsRank {
                Text("\(model.rank)")
                    .font(Theme.Typography.caption2)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .frame(minWidth: 18, alignment: .trailing)
            }

            CoinGlyph(symbol: model.symbol, seed: model.id)
                .padding(.trailing, Theme.Spacing.xs)

            // The name column is the row's flexible element: it truncates so the price
            // never does. `minWidth` is what stops SwiftUI from squeezing it to a
            // one-character-per-line sliver when the price runs long.
            VStack(alignment: .leading, spacing: 1) {
                Text(model.symbol)
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Text(model.name)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 56, alignment: .leading)
            .layoutPriority(1)

            Spacer(minLength: Theme.Spacing.xs)

            if sparklineVisible {
                Sparkline(values: model.sparkline, tint: trendTint)
                    .frame(width: Theme.Size.sparklineWidth, height: Theme.Size.sparklineHeight)
            }

            VStack(alignment: .trailing, spacing: 1) {
                FlashingPriceText(text: model.priceText, direction: model.direction)
                PriceChangeBadge(percent: model.changePercent, style: .plain)
            }
            .layoutPriority(2)
        }
    }

    private func watchButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: model.isWatched ? "star.fill" : "star")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(model.isWatched ? Theme.Colors.accent : Theme.Colors.textTertiary)
                .frame(width: Theme.Size.iconButton, height: Theme.Size.iconButton)
                .contentShape(Rectangle())
                .symbolEffect(.bounce, value: model.isWatched)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isWatched ? "Remove \(model.name) from watchlist" : "Add \(model.name) to watchlist")
    }

    private var accessibilityLabel: String {
        let direction = PriceDirection.from(percentChange: model.changePercent)
        return "\(model.name), rank \(model.rank), \(model.priceText), "
            + "\(direction.accessibilityWord) \(PercentFormatter.plain(abs(model.changePercent))) in 24 hours"
    }
}

/// Placeholder row shown while the market seed loads.
struct CoinRowSkeleton: View {
    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Circle()
                .fill(Theme.Colors.surfaceMuted)
                .frame(width: Theme.Size.glyph, height: Theme.Size.glyph)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                bar(width: 54, height: 12)
                bar(width: 92, height: 10)
            }

            Spacer(minLength: Theme.Spacing.sm)

            VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                bar(width: 76, height: 12)
                bar(width: 44, height: 10)
            }
        }
        .padding(.vertical, Theme.Spacing.sm)
        .frame(minHeight: Theme.Size.rowMinHeight)
        .shimmering()
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
            .fill(Theme.Colors.surfaceMuted)
            .frame(width: width, height: height)
    }
}

#Preview("Coin rows") {
    List {
        ForEach(CoinRowModel.samples) { model in
            CoinRow(model: model, onToggleWatch: {})
                .listRowBackground(Theme.Colors.surface)
        }
        CoinRowSkeleton()
            .listRowBackground(Theme.Colors.surface)
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .screenBackground()
}
