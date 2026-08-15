//
//  DesignSystemGalleryView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// A living style guide, shipped inside the app.
///
/// Xcode previews cover one component at a time; this screen shows the whole set together
/// on a real device, in the real appearance, at the user's real Dynamic Type size — which
/// is where spacing and contrast problems actually surface. It is also the fastest way to
/// review the design language without any data layer being wired up.
struct DesignSystemGalleryView: View {
    @State private var isWatched = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                colours
                typography
                buttons
                marketRows
                signals
                stats
                states
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.lg)
        }
        .navigationTitle("Design system")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .screenBackground()
    }

    // MARK: - Sections

    private var colours: some View {
        section("Colour") {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.sm), count: 3),
                spacing: Theme.Spacing.sm
            ) {
                ForEach(Self.swatches, id: \.name) { swatch in
                    VStack(spacing: Theme.Spacing.xs) {
                        RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                            .fill(swatch.color)
                            .frame(height: 44)
                            .hairlineBorder(cornerRadius: Theme.Radius.sm)
                        Text(swatch.name)
                            .font(Theme.Typography.caption2)
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
    }

    private var typography: some View {
        section("Typography") {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text("Large title").font(Theme.Typography.largeTitle)
                Text("Title").font(Theme.Typography.title)
                Text("Headline").font(Theme.Typography.headline)
                Text("Body — prose uses the default face for readability.")
                    .font(Theme.Typography.body)
                Text("Caption / secondary")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text("$67,240.50")
                    .font(Theme.Typography.priceHero)
                Text("Numerals are rounded and monospaced, so a ticking price never nudges its neighbours.")
                    .font(Theme.Typography.footnote)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .foregroundStyle(Theme.Colors.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var buttons: some View {
        section("Buttons") {
            VStack(spacing: Theme.Spacing.md) {
                Button("Primary action") {}
                    .buttonStyle(.ct(.primary, fillsWidth: true))
                HStack(spacing: Theme.Spacing.md) {
                    Button("Secondary") {}
                        .buttonStyle(.ct(.secondary))
                    Button("Ghost") {}
                        .buttonStyle(.ct(.ghost))
                    Button("Remove") {}
                        .buttonStyle(.ct(.destructive))
                }
                HStack(spacing: Theme.Spacing.md) {
                    Button("Compact") {}
                        .buttonStyle(.ct(.secondary, size: .compact))
                    Button("Disabled") {}
                        .buttonStyle(.ct(.primary, size: .compact))
                        .disabled(true)
                }
            }
        }
    }

    private var marketRows: some View {
        section("Market row") {
            VStack(spacing: 0) {
                ForEach(Array(CoinRowModel.samples.enumerated()), id: \.element.id) { index, model in
                    CoinRow(
                        model: index == 0 ? model.toggling(isWatched) : model,
                        onToggleWatch: index == 0 ? { isWatched.toggle() } : nil
                    )
                    Divider().overlay(Theme.Colors.separator)
                }
                CoinRowSkeleton()
            }
            .padding(.horizontal, Theme.Spacing.md)
            .ctCard(padding: 0, cornerRadius: Theme.Radius.lg)
        }
    }

    private var signals: some View {
        section("Market signal") {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                HStack(spacing: Theme.Spacing.md) {
                    PriceChangeBadge(percent: 4.82)
                    PriceChangeBadge(percent: -2.31)
                    PriceChangeBadge(percent: 0)
                }
                HStack(spacing: Theme.Spacing.xl) {
                    ForEach(Self.trends, id: \.name) { trend in
                        VStack(spacing: Theme.Spacing.xs) {
                            Sparkline(values: trend.values, tint: trend.tint)
                                .frame(width: 76, height: 34)
                            Text(trend.name)
                                .font(Theme.Typography.caption2)
                                .foregroundStyle(Theme.Colors.textTertiary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var stats: some View {
        section("Stat tiles") {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: Theme.Spacing.md), GridItem(.flexible())],
                spacing: Theme.Spacing.md
            ) {
                StatTile(label: "Market cap", value: "$1.32T", symbolName: "chart.pie.fill")
                StatTile(label: "24h volume", value: "$48.20B", symbolName: "arrow.left.arrow.right")
                StatTile(label: "Circulating", value: "19.7M", caption: "of 21M BTC")
                StatTile(
                    label: "Total P/L",
                    value: "+$1,204.30",
                    valueColor: Theme.Colors.positive,
                    symbolName: "arrow.up.right"
                )
            }
        }
    }

    private var states: some View {
        section("States") {
            VStack(spacing: Theme.Spacing.lg) {
                LoadingView(message: "Loading the market…")
                    .frame(height: 120)
                    .ctCard(padding: Theme.Spacing.md, cornerRadius: Theme.Radius.lg, showsShadow: false)

                EmptyStateView(
                    symbolName: "magnifyingglass",
                    title: "No matches",
                    message: "Nothing in the market matches that search."
                )
                .ctCard(padding: Theme.Spacing.sm, cornerRadius: Theme.Radius.lg, showsShadow: false)

                ErrorView(error: .network, onRetry: {})
                    .ctCard(padding: Theme.Spacing.sm, cornerRadius: Theme.Radius.lg, showsShadow: false)
            }
        }
    }

    // MARK: - Building blocks

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            SectionHeader(title)
            content()
        }
    }

    private struct Swatch {
        let name: String
        let color: Color
    }

    private struct Trend {
        let name: String
        let values: [Double]
        let tint: Color
    }

    private static let swatches: [Swatch] = [
        Swatch(name: "background", color: Theme.Colors.background),
        Swatch(name: "surface", color: Theme.Colors.surface),
        Swatch(name: "surfaceMuted", color: Theme.Colors.surfaceMuted),
        Swatch(name: "separator", color: Theme.Colors.separator),
        Swatch(name: "textPrimary", color: Theme.Colors.textPrimary),
        Swatch(name: "textSecondary", color: Theme.Colors.textSecondary),
        Swatch(name: "accent", color: Theme.Colors.accent),
        Swatch(name: "accentSoft", color: Theme.Colors.accentSoft),
        Swatch(name: "positive", color: Theme.Colors.positive),
        Swatch(name: "positiveSoft", color: Theme.Colors.positiveSoft),
        Swatch(name: "negative", color: Theme.Colors.negative),
        Swatch(name: "negativeSoft", color: Theme.Colors.negativeSoft)
    ]

    private static let trends: [Trend] = [
        Trend(name: "rising", values: [12, 11.4, 12.8, 12.2, 13.9, 13.1, 15.2, 16.4], tint: Theme.Colors.positive),
        Trend(name: "falling", values: [16, 15.2, 15.6, 14.1, 14.4, 13.0, 12.6, 11.8], tint: Theme.Colors.negative),
        Trend(name: "flat", values: [10, 10, 10, 10], tint: Theme.Colors.textTertiary)
    ]
}

private extension CoinRowModel {
    /// Rebuilds the sample with a different watch state so the gallery's star is
    /// interactive without needing a store behind it.
    func toggling(_ watched: Bool) -> CoinRowModel {
        CoinRowModel(
            id: id,
            rank: rank,
            symbol: symbol,
            name: name,
            priceText: priceText,
            changePercent: changePercent,
            sparkline: sparkline,
            direction: direction,
            isWatched: watched
        )
    }
}

#Preview {
    NavigationStack {
        DesignSystemGalleryView()
    }
}
