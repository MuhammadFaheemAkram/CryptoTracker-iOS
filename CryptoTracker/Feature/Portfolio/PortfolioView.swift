//
//  PortfolioView.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import SwiftUI

/// Holdings, valued continuously (Phase 7A: one row per coin, from the ledger).
///
/// Everything on this screen — the header total, every row's value and P/L, every wedge of
/// the donut — comes out of one `PortfolioValuation`. There is no arithmetic in this file
/// beyond formatting, which is why the header can never disagree with the rows.
struct PortfolioView: View {
    @Environment(Router.self) private var router
    @State private var model: PortfolioViewModel

    init(model: PortfolioViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .navigationTitle(AppTab.portfolio.title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.present(.addTransaction(coinID: nil, type: .buy))
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a transaction")
                }
            }
            .screenBackground()
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .empty:
            EmptyStateView(
                symbolName: "chart.pie",
                title: "No transactions yet",
                message: "Add what you bought, sold or received and CryptoTracker values it "
                    + "continuously — total, profit and loss, all moving with the market.",
                actionTitle: "Add a transaction",
                action: { router.present(.addTransaction(coinID: nil, type: .buy)) }
            )
            .frame(maxHeight: .infinity)

        case .loaded(let valuation):
            list(valuation)
        }
    }

    private func list(_ valuation: PortfolioValuation) -> some View {
        List {
            Section {
                PortfolioSummaryCard(valuation: valuation, currency: model.currency)
                    .listRowInsets(EdgeInsets(
                        top: Theme.Spacing.sm,
                        leading: Theme.Spacing.lg,
                        bottom: Theme.Spacing.md,
                        trailing: Theme.Spacing.lg
                    ))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            Section {
                AllocationCard(valuation: valuation, currency: model.currency)
                    .listRowInsets(EdgeInsets(
                        top: 0,
                        leading: Theme.Spacing.lg,
                        bottom: Theme.Spacing.md,
                        trailing: Theme.Spacing.lg
                    ))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            Section {
                ForEach(valuation.positions) { position in
                    Button {
                        router.push(.coinHistory(id: position.coin.id), in: .portfolio)
                    } label: {
                        PositionRow(
                            position: position,
                            currency: model.currency,
                            totalValue: valuation.totalValue
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Theme.Colors.separator)
                }
            } header: {
                SectionHeader("Holdings")
                    .textCase(nil)
            } footer: {
                VStack(spacing: Theme.Spacing.xs) {
                    Text("\(valuation.positions.count) holdings · revalued on every tick")
                    if model.pendingCount > 0 {
                        // Saved on this phone; the sync sends them when someone is signed in.
                        Label("\(model.pendingCount) not synced yet", systemImage: "icloud.slash")
                    }
                    if valuation.hasMissingRates {
                        Text("Some costs use an estimated exchange rate.")
                    }
                    if valuation.currency.isFallback {
                        Text("Shown in US dollars until today's exchange rates load.")
                    }
                }
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, Theme.Spacing.md)
            }

            if !valuation.closed.isEmpty {
                Section {
                    ForEach(valuation.closed) { closed in
                        Button {
                            router.push(.coinHistory(id: closed.coin.id), in: .portfolio)
                        } label: {
                            ClosedRow(closed: closed, currency: model.currency)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Theme.Colors.separator)
                    }
                } header: {
                    SectionHeader("Sold")
                        .textCase(nil)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

// MARK: - Summary

/// Total value, profit and loss, and the day's move.
private struct PortfolioSummaryCard: View {
    let valuation: PortfolioValuation
    let currency: DisplayCurrency

    private var profitDirection: PriceDirection {
        .from(percentChange: PercentFormatter.rounded(valuation.totalProfitPct))
    }

    var body: some View {
        HeroCard(
            eyebrow: "Total value",
            title: MoneyFormatter.price(valuation.totalValue, code: currency.code)
        ) {
            HStack(spacing: Theme.Spacing.lg) {
                figure(
                    label: "Profit / loss",
                    value: MoneyFormatter.signed(valuation.totalProfit, code: currency.code),
                    detail: PercentFormatter.signed(valuation.totalProfitPct)
                )
                Divider()
                    .frame(height: 30)
                    .overlay(.white.opacity(0.25))
                figure(
                    label: "24h",
                    value: PercentFormatter.signed(valuation.change24hPct),
                    detail: MoneyFormatter.compact(valuation.totalCost, code: currency.code) + " invested"
                )
                if valuation.totalRealized != 0 {
                    Divider()
                        .frame(height: 30)
                        .overlay(.white.opacity(0.25))
                    // Phase 7A: profit already made by selling. History, so it doesn't move with the market.
                    figure(
                        label: "Realised",
                        value: MoneyFormatter.signed(valuation.totalRealized, code: currency.code),
                        detail: "from sales"
                    )
                }
            }
            .padding(.top, Theme.Spacing.xs)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Total value \(MoneyFormatter.price(valuation.totalValue, code: currency.code)), "
            + "profit \(MoneyFormatter.signed(valuation.totalProfit, code: currency.code)), "
            + "\(PercentFormatter.signed(valuation.change24hPct)) in 24 hours"
        )
        .animation(Theme.Motion.standard, value: valuation.totalValue)
        // The hero's own colour carries the brand; profit is signed in text rather than in
        // green or red, because green text on a violet gradient is unreadable.
        .environment(\.colorScheme, .dark)
        .id(profitDirection)
    }

    private func figure(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(Theme.Typography.caption2)
                .kerning(0.6)
                .foregroundStyle(.white.opacity(0.7))
            Text(value)
                .font(Theme.Typography.price)
                .foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(detail)
                .font(Theme.Typography.caption2)
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Allocation

private struct AllocationCard: View {
    let valuation: PortfolioValuation
    let currency: DisplayCurrency

    private var slices: [AllocationSlice] { valuation.allocationSlices() }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            SectionHeader("Allocation")

            AllocationDonut(
                slices: slices,
                centerTitle: MoneyFormatter.compact(valuation.totalValue, code: currency.code),
                centerSubtitle: "\(slices.count) assets"
            )
            .frame(height: 200)

            AllocationLegend(slices: slices)
        }
        .ctCard(padding: Theme.Spacing.lg, cornerRadius: Theme.Radius.lg)
    }
}

// MARK: - Position row

private struct PositionRow: View {
    let position: PortfolioPosition
    let currency: DisplayCurrency
    let totalValue: Decimal

    private var profitDirection: PriceDirection {
        .from(percentChange: PercentFormatter.rounded(position.profitPct))
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            CoinGlyph(symbol: position.coin.symbol, seed: position.coin.id)
                .padding(.trailing, Theme.Spacing.xs)

            VStack(alignment: .leading, spacing: 1) {
                Text(position.coin.symbol.uppercased())
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Text(MoneyFormatter.amount(position.amount, symbol: position.coin.symbol))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                Text("\(PercentFormatter.plain(position.allocation(of: totalValue), fractionDigits: 1)) of portfolio")
                    .font(Theme.Typography.caption2)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }
            .frame(minWidth: 56, alignment: .leading)
            .layoutPriority(1)

            Spacer(minLength: Theme.Spacing.xs)

            VStack(alignment: .trailing, spacing: 1) {
                FlashingPriceText(
                    text: MoneyFormatter.price(position.currentValue, code: currency.code),
                    direction: position.direction
                )
                Text(MoneyFormatter.signed(position.profit, code: currency.code))
                    .font(Theme.Typography.priceSmall)
                    .foregroundStyle(profitDirection.tint)
                    .contentTransition(.numericText())
                Text(PercentFormatter.signed(position.profitPct))
                    .font(Theme.Typography.caption2)
                    .foregroundStyle(profitDirection.tint.opacity(0.8))
            }
            .layoutPriority(2)
        }
        .padding(.vertical, Theme.Spacing.sm)
        .frame(minHeight: Theme.Size.rowMinHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(position.coin.name), "
            + "\(MoneyFormatter.amount(position.amount, symbol: position.coin.symbol)), "
            + "worth \(MoneyFormatter.price(position.currentValue, code: currency.code)), "
            + "profit \(MoneyFormatter.signed(position.profit, code: currency.code))"
        )
    }
}

// MARK: - Closed row

/// A coin sold completely: what selling it made.
private struct ClosedRow: View {
    let closed: ClosedPosition
    let currency: DisplayCurrency

    private var direction: PriceDirection {
        closed.realized > 0 ? .up : (closed.realized < 0 ? .down : .flat)
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            CoinGlyph(symbol: closed.coin.symbol, seed: closed.coin.id)
                .padding(.trailing, Theme.Spacing.xs)
            VStack(alignment: .leading, spacing: 1) {
                Text(closed.coin.symbol.uppercased())
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("\(closed.transactions) transactions · all sold")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(MoneyFormatter.signed(closed.realized, code: currency.code))
                    .font(Theme.Typography.priceSmall)
                    .foregroundStyle(direction.tint)
                Text("realised")
                    .font(Theme.Typography.caption2)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .padding(.vertical, Theme.Spacing.sm)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Portfolio") {
    let environment = AppEnvironment.preview()
    return NavigationStack {
        PortfolioView(model: environment.makePortfolioViewModel())
    }
    .environment(environment)
    .environment(environment.router)
}
