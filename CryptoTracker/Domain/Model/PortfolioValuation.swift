//
//  PortfolioValuation.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// One holding, valued at the current price.
///
/// Everything here is derived. Nothing is stored, and nothing is cached — a position is
/// what a holding and a quote add up to at this instant, recomputed on every tick.
/// One coin held, valued (Phase 7A: one row per COIN, computed from its ledger).
///
/// Before 7A a row was one holding ("0.5 BTC bought at 58,000"); two purchases of Bitcoin were two rows. Now
/// the transactions are replayed FIFO (`Ledger`) and a row is what is left of a coin: how much, what it cost
/// (the open lots), and what selling part of it already made (`realized`). All money is in the display
/// currency: costs converted at each transaction's own day's rate, the price at today's.
struct PortfolioPosition: Identifiable, Sendable, Equatable {
    let coin: Coin
    let amount: Decimal
    /// What the coins still held cost, fees included (FIFO).
    let costBasis: Decimal
    /// Profit already made by selling part of this coin.
    let realized: Decimal
    /// The price now, in the display currency.
    let currentPrice: Decimal
    let change24hPct: Double
    let direction: PriceDirection
    /// How many ledger entries made this position.
    let transactions: Int

    var id: String { coin.id }

    var currentValue: Decimal { amount * currentPrice }
    /// UNREALISED profit: what the coins held would make if sold now.
    var profit: Decimal { currentValue - costBasis }

    /// What one coin cost on average: the break-even price.
    var averageCost: Decimal { amount == 0 ? 0 : costBasis / amount }

    /// Profit as a percentage of what was paid.
    ///
    /// A zero cost basis returns zero rather than infinity. An airdrop is all profit in
    /// absolute terms, but "∞ %" is not a number a user can read, and dividing by it would
    /// poison every total it touches.
    var profitPct: Double {
        guard costBasis != 0 else { return 0 }
        return (profit / costBasis).doubleValue * 100
    }

    /// This position's share of a total, as a percentage.
    func allocation(of total: Decimal) -> Double {
        guard total != 0 else { return 0 }
        return (currentValue / total).doubleValue * 100
    }
}

/// A coin sold completely: nothing held, but the profit it made is real and stays on the screen.
struct ClosedPosition: Identifiable, Sendable, Equatable {
    let coin: Coin
    let realized: Decimal
    let transactions: Int

    var id: String { coin.id }
}

struct PortfolioValuation: Sendable, Equatable {
    let positions: [PortfolioPosition]
    /// Phase 7A: coins sold completely, by name.
    let closed: [ClosedPosition]
    /// Phase 7A: the currency every amount here is in.
    let currency: DisplayCurrency
    /// Phase 7A: some transaction's exchange rate wasn't known, so its cost was counted 1:1.
    let hasMissingRates: Bool
    let totalValue: Decimal
    let totalCost: Decimal
    /// Unrealised: moves with the market.
    let totalProfit: Decimal
    let totalProfitPct: Double
    /// Phase 7A: realised profit, open positions' partial sales plus every closed position.
    let totalRealized: Decimal
    /// Weighted 24h change of the whole portfolio.
    let change24hPct: Double

    static let empty = PortfolioValuation(positions: [])

    /// Nothing held and nothing ever sold.
    var isEmpty: Bool { positions.isEmpty && closed.isEmpty }

    init(
        positions: [PortfolioPosition],
        closed: [ClosedPosition] = [],
        currency: DisplayCurrency = .usd,
        hasMissingRates: Bool = false
    ) {
        // Sorted by what they are worth now: the biggest holding is the one a user opens
        // the screen to check. Rank breaks ties so the order never wobbles between ticks.
        self.positions = positions.sorted {
            $0.currentValue == $1.currentValue
                ? $0.coin.rank < $1.coin.rank
                : $0.currentValue > $1.currentValue
        }
        self.closed = closed.sorted { $0.coin.name < $1.coin.name }
        self.currency = currency
        self.hasMissingRates = hasMissingRates

        let value = positions.reduce(Decimal.zero) { $0 + $1.currentValue }
        let cost = positions.reduce(Decimal.zero) { $0 + $1.costBasis }

        self.totalValue = value
        self.totalCost = cost
        self.totalProfit = value - cost
        self.totalProfitPct = cost == 0 ? 0 : ((value - cost) / cost).doubleValue * 100
        self.totalRealized = positions.reduce(Decimal.zero) { $0 + $1.realized }
            + closed.reduce(Decimal.zero) { $0 + $1.realized }
        self.change24hPct = Self.weightedChange24h(positions: positions, totalValue: value)
    }

    /// The portfolio's own 24h change.
    ///
    /// Not an average of each coin's percentage — that would weight a $10 position the same
    /// as a $10,000 one. Instead the value 24 hours ago is reconstructed from each coin's
    /// own change, and the two totals are compared:
    ///
    /// ```text
    /// valueThen = Σ amount × price ÷ (1 + change/100)
    /// change    = (valueNow ÷ valueThen − 1) × 100
    /// ```
    private static func weightedChange24h(
        positions: [PortfolioPosition],
        totalValue: Decimal
    ) -> Double {
        guard totalValue != 0 else { return 0 }

        var valueThen = Decimal.zero
        for position in positions {
            let factor = 1 + position.change24hPct / 100
            // A coin reported as down 100 % or worse has no meaningful "price then";
            // treating it as unchanged keeps one bad input from wrecking the total.
            guard factor > 0 else {
                valueThen += position.currentValue
                continue
            }
            valueThen += position.currentValue / Decimal(factor)
        }

        guard valueThen != 0 else { return 0 }
        return (totalValue / valueThen - 1).doubleValue * 100
    }

    /// Slices for the allocation chart, aggregated **per coin**.
    ///
    /// Since 7A rows are already one per coin; the grouping stays as a guarantee, because a
    /// donut with two Bitcoin wedges reads as a bug.
    func allocationSlices(limit: Int = 6) -> [AllocationSlice] {
        guard totalValue != 0 else { return [] }

        var byCoin: [String: AllocationSlice] = [:]
        for position in positions {
            let existing = byCoin[position.coin.id]
            byCoin[position.coin.id] = AllocationSlice(
                id: position.coin.id,
                label: position.coin.symbol.uppercased(),
                value: (existing?.value ?? 0) + position.currentValue,
                percentage: 0
            )
        }

        let sorted = byCoin.values.sorted { $0.value > $1.value }
        let head = sorted.prefix(limit)
        let tail = sorted.dropFirst(limit)

        var slices = head.map {
            AllocationSlice(
                id: $0.id,
                label: $0.label,
                value: $0.value,
                percentage: ($0.value / totalValue).doubleValue * 100
            )
        }

        // Everything past the limit collapses into one wedge, rather than a fringe of
        // slivers too thin to see or label.
        if !tail.isEmpty {
            let remainder = tail.reduce(Decimal.zero) { $0 + $1.value }
            slices.append(
                AllocationSlice(
                    id: "other",
                    label: "Other",
                    value: remainder,
                    percentage: (remainder / totalValue).doubleValue * 100
                )
            )
        }

        return slices
    }
}

/// One wedge of the allocation chart.
struct AllocationSlice: Identifiable, Sendable, Equatable {
    let id: String
    let label: String
    let value: Decimal
    let percentage: Double
}
