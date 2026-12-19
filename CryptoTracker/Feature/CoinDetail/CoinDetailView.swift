//
//  CoinDetailView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// One coin: live header, growing price chart, market stats.
///
/// Formatting happens in the view here rather than in the view model, unlike the market
/// row. The market's price string is *derived* — currency is one of the pipeline's inputs,
/// so the formatted text is part of the result. This screen has a dozen different formats
/// (price, compact market cap, coin supply, percentages) applied once each to one coin;
/// pushing all of that into a display model would be ceremony without a payoff.
struct CoinDetailView: View {
    @Environment(Router.self) private var router
    @State private var model: CoinDetailViewModel

    init(model: CoinDetailViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(model.detail?.coin.symbol.uppercased() ?? "")
            .toolbar {
                if let detail = model.detail {
                    ToolbarItem(placement: .topBarTrailing) {
                        watchButton(isWatched: detail.isWatched)
                    }
                }
            }
            .screenBackground()
            .alert(
                "Couldn't update your watchlist",
                isPresented: Binding(
                    get: { model.actionError != nil },
                    set: { if !$0 { model.dismissError() } }
                ),
                presenting: model.actionError
            ) { _ in
                Button("OK", role: .cancel) { model.dismissError() }
            } message: { error in
                Text(error.recoverySuggestion ?? "Try again in a moment.")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            LoadingView(message: "Loading the market…")

        case .notFound:
            ErrorView(error: .notFound)
                .frame(maxHeight: .infinity)

        case .loaded(let detail):
            ScrollView {
                VStack(spacing: Theme.Spacing.xl) {
                    header(detail)
                    addToPortfolioButton(detail)
                    chart(detail)
                    stats(detail)
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Header

    private func header(_ detail: CoinDetail) -> some View {
        VStack(spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                CoinGlyph(symbol: detail.coin.symbol, seed: detail.coin.id, size: Theme.Size.glyphLarge)

                VStack(alignment: .leading, spacing: 2) {
                    Text(detail.coin.name)
                        .font(Theme.Typography.title3)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text("Rank #\(detail.coin.rank)")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }

                Spacer(minLength: Theme.Spacing.sm)
            }

            VStack(spacing: Theme.Spacing.sm) {
                FlashingPriceText(
                    text: MoneyFormatter.price(model.currency.fromUSD(detail.quote.price), code: model.currency.code),
                    direction: detail.direction,
                    font: Theme.Typography.priceHero
                )
                PriceChangeBadge(percent: detail.quote.change24hPct)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, Theme.Spacing.sm)
    }

    // MARK: - Actions

    private func addToPortfolioButton(_ detail: CoinDetail) -> some View {
        VStack(spacing: Theme.Spacing.sm) {
            if let held = model.heldAmount {
                Text("You hold " + MoneyFormatter.amount(held, symbol: detail.coin.symbol))
                    .font(Theme.Typography.footnote)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Button("Add transaction") {
                router.present(.addTransaction(coinID: detail.coin.id, type: .buy))
            }
            .buttonStyle(.ct(.primary, fillsWidth: true))
            // Phase 7B. Signed out, the alert sheet would have nowhere to save: sign-in comes first.
            Button {
                router.present(model.isSignedIn ? .newAlert(coinID: detail.coin.id) : .signIn)
            } label: {
                Label("Set price alert", systemImage: "bell.badge")
            }
            .buttonStyle(.ct(.secondary, fillsWidth: true))
        }
    }

    // MARK: - Chart

    private func chart(_ detail: CoinDetail) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                SectionHeader("Price")
                Spacer()
                if detail.quote.isStale {
                    // The server says this price is older than its source allows: never shown as live.
                    Label("As of " + detail.quote.updatedAt.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            Picker("Range", selection: $model.range) {
                ForEach(ChartRange.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)

            ZStack {
                PriceChartView(
                    points: model.chartPoints,
                    tint: PriceDirection.from(percentChange: detail.quote.change24hPct).tint,
                    // The live range spans a couple of minutes, so minute:second is both
                    // the useful precision and narrow enough not to clip at the chart's
                    // right edge — a full 12-hour time with AM/PM does not fit.
                    axisFormat: model.range.axisFormat,
                    accessibilityDescription: chartDescription(detail)
                )
                .opacity(model.isLoadingChart ? 0.25 : 1)

                if model.isLoadingChart {
                    BrandSpinner(size: 26, lineWidth: 3)
                } else if let error = model.chartError {
                    VStack(spacing: Theme.Spacing.sm) {
                        Text(error.errorDescription ?? "Couldn't load the chart")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        Button("Try again") { model.retryChart() }
                            .font(Theme.Typography.callout)
                    }
                }
            }
            .frame(height: 220)

            Text(model.range == .live
                 ? "The last hour minute by minute, then every price since you opened this screen."
                 : "Closed buckets from the server, then the live price.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .ctCard(padding: Theme.Spacing.lg, cornerRadius: Theme.Radius.lg)
    }

    private func chartDescription(_ detail: CoinDetail) -> String {
        let points = model.chartPoints
        guard let first = points.first, let last = points.last else {
            return "Price chart for \(detail.coin.name); no data yet"
        }
        let from = MoneyFormatter.price(first.price, code: model.currency.code)
        let to = MoneyFormatter.price(last.price, code: model.currency.code)
        return "Price chart for \(detail.coin.name), \(points.count) points, from \(from) to \(to)"
    }

    // MARK: - Stats

    private func stats(_ detail: CoinDetail) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            SectionHeader("Market stats")

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: Theme.Spacing.md), GridItem(.flexible())],
                spacing: Theme.Spacing.md
            ) {
                StatTile(
                    label: "Market cap",
                    value: MoneyFormatter.compact(model.currency.fromUSD(detail.coin.marketCap), code: model.currency.code),
                    symbolName: "chart.pie.fill"
                )
                StatTile(
                    label: "24h volume",
                    value: MoneyFormatter.compact(model.currency.fromUSD(detail.coin.volume24h), code: model.currency.code),
                    symbolName: "arrow.left.arrow.right"
                )
                StatTile(
                    label: "Circulating",
                    value: compactSupply(detail.coin.circulatingSupply, symbol: detail.coin.symbol),
                    caption: supplyCaption(detail.coin)
                )
                StatTile(
                    label: "All-time high",
                    value: MoneyFormatter.price(model.currency.fromUSD(detail.coin.allTimeHigh), code: model.currency.code),
                    caption: athCaption(detail),
                    symbolName: "trophy.fill"
                )
            }
        }
    }

    private func compactSupply(_ value: Decimal, symbol: String) -> String {
        let units: [(threshold: Decimal, suffix: String)] = [
            (Decimal(1_000_000_000_000), "T"),
            (Decimal(1_000_000_000), "B"),
            (Decimal(1_000_000), "M"),
            (Decimal(1_000), "K")
        ]
        for unit in units where value >= unit.threshold {
            let scaled = (value / unit.threshold).rounded(2)
            return "\(MoneyFormatter.amount(scaled, maxFractionDigits: 2))\(unit.suffix) \(symbol.uppercased())"
        }
        return MoneyFormatter.amount(value.rounded(2), symbol: symbol, maxFractionDigits: 2)
    }

    private func supplyCaption(_ coin: Coin) -> String? {
        guard coin.totalSupply > 0 else { return nil }
        let ratio = ((coin.circulatingSupply / coin.totalSupply) * 100).doubleValue
        return "\(PercentFormatter.plain(ratio, fractionDigits: 0)) of total supply"
    }

    private func athCaption(_ detail: CoinDetail) -> String? {
        guard detail.coin.allTimeHigh > 0 else { return nil }
        let ratio = ((detail.quote.price / detail.coin.allTimeHigh - 1) * 100).doubleValue
        return "\(PercentFormatter.signed(ratio)) from high"
    }

    // MARK: - Watch

    private func watchButton(isWatched: Bool) -> some View {
        Button {
            model.toggleStar()
        } label: {
            Image(systemName: isWatched ? "star.fill" : "star")
                .foregroundStyle(isWatched ? Theme.Colors.accent : Theme.Colors.textSecondary)
                .symbolEffect(.bounce, value: isWatched)
        }
        .accessibilityLabel(isWatched ? "Remove from watchlist" : "Add to watchlist")
    }
}

#Preview("Coin detail") {
    let environment = AppEnvironment.preview()
    return NavigationStack {
        CoinDetailView(model: environment.makeCoinDetailViewModel(coinID: "bitcoin"))
    }
    .environment(environment)
    .environment(environment.router)
    .task {
        _ = try? await environment.loadMarket.execute()
        environment.resumeLiveUpdates()
    }
}
