//
//  PortfolioValuationTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import Testing
@testable import CryptoTracker

/// The arithmetic a portfolio app cannot get wrong.
///
/// All of it is pure — a position is a coin's ledger and a quote added together — so none of
/// these tests need a store, a stream or a clock.
@Suite("Portfolio valuation")
struct PortfolioValuationTests {

    private func position(
        coin: Coin = .fixture(),
        amount: Decimal,
        buyPrice: Decimal,
        currentPrice: Decimal,
        change24hPct: Double = 0
    ) -> PortfolioPosition {
        // Phase 7A: a position carries its cost basis (from the FIFO replay); one purchase at `buyPrice` is
        // the simplest ledger behind it.
        PortfolioPosition(
            coin: coin,
            amount: amount,
            costBasis: amount * buyPrice,
            realized: 0,
            currentPrice: currentPrice,
            change24hPct: change24hPct,
            direction: .flat,
            transactions: 1
        )
    }

    // MARK: - One position

    @Test("Value, cost and profit are amount times price")
    func positionArithmetic() {
        let btc = position(amount: 2, buyPrice: 30_000, currentPrice: 40_000)

        #expect(btc.currentValue == 80_000)
        #expect(btc.costBasis == 60_000)
        #expect(btc.profit == 20_000)
        #expect(abs(btc.profitPct - 33.3333) < 0.001)
    }

    @Test("A loss is negative in both money and percent")
    func lossIsNegative() {
        let position = position(amount: 1, buyPrice: 100, currentPrice: 75)

        #expect(position.profit == -25)
        #expect(abs(position.profitPct - (-25)) < 0.001)
    }

    @Test("A zero cost basis reports zero percent, not infinity")
    func zeroCostBasis() {
        // An airdrop is all profit in absolute terms, but "∞ %" is not a number anyone can
        // read — and dividing by it would poison every total it touches.
        let airdrop = position(amount: 1_000, buyPrice: 0, currentPrice: 2)

        #expect(airdrop.currentValue == 2_000)
        #expect(airdrop.costBasis == 0)
        #expect(airdrop.profit == 2_000)
        #expect(airdrop.profitPct == 0)
    }

    @Test("A fractional amount keeps its precision")
    func fractionalAmounts() {
        // 0.1 cannot be represented in binary floating point; this is why money is Decimal.
        let position = position(
            amount: Decimal(string: "0.1")!,
            buyPrice: Decimal(string: "0.2")!,
            currentPrice: Decimal(string: "0.3")!
        )

        #expect(position.costBasis == Decimal(string: "0.02")!)
        #expect(position.currentValue == Decimal(string: "0.03")!)
        #expect(position.profit == Decimal(string: "0.01")!)
    }

    @Test("Allocation is a share of the total, and safe at zero")
    func allocation() {
        let position = position(amount: 1, buyPrice: 0, currentPrice: 250)

        #expect(abs(position.allocation(of: 1_000) - 25) < 0.001)
        #expect(position.allocation(of: 0) == 0)
    }

    // MARK: - Totals

    @Test("Totals are the sum of the positions")
    func totals() {
        let valuation = PortfolioValuation(positions: [
            position(amount: 1, buyPrice: 100, currentPrice: 150),   // +50
            position(amount: 2, buyPrice: 50, currentPrice: 40)      // -20
        ])

        #expect(valuation.totalValue == 230)
        #expect(valuation.totalCost == 200)
        #expect(valuation.totalProfit == 30)
        #expect(abs(valuation.totalProfitPct - 15) < 0.001)
    }

    @Test("An all-airdrop portfolio has zero cost and zero percent, but real value")
    func allZeroCost() {
        let valuation = PortfolioValuation(positions: [
            position(amount: 10, buyPrice: 0, currentPrice: 5)
        ])

        #expect(valuation.totalValue == 50)
        #expect(valuation.totalCost == 0)
        #expect(valuation.totalProfit == 50)
        #expect(valuation.totalProfitPct == 0)
    }

    @Test("An empty portfolio is all zeroes rather than a divide by zero")
    func emptyPortfolio() {
        let valuation = PortfolioValuation.empty

        #expect(valuation.isEmpty)
        #expect(valuation.totalValue == 0)
        #expect(valuation.totalProfitPct == 0)
        #expect(valuation.change24hPct == 0)
        #expect(valuation.allocationSlices().isEmpty)
    }

    @Test("Positions are ordered by what they are worth now")
    func positionsSortedByValue() {
        let valuation = PortfolioValuation(positions: [
            position(coin: .fixture(id: "small", rank: 1), amount: 1, buyPrice: 0, currentPrice: 10),
            position(coin: .fixture(id: "large", rank: 9), amount: 1, buyPrice: 0, currentPrice: 900),
            position(coin: .fixture(id: "medium", rank: 5), amount: 1, buyPrice: 0, currentPrice: 100)
        ])

        #expect(valuation.positions.map(\.coin.id) == ["large", "medium", "small"])
    }

    @Test("Equal values fall back to rank, so the order never wobbles between ticks")
    func equalValuesBreakTiesByRank() {
        let valuation = PortfolioValuation(positions: [
            position(coin: .fixture(id: "c", rank: 3), amount: 1, buyPrice: 0, currentPrice: 100),
            position(coin: .fixture(id: "a", rank: 1), amount: 1, buyPrice: 0, currentPrice: 100),
            position(coin: .fixture(id: "b", rank: 2), amount: 1, buyPrice: 0, currentPrice: 100)
        ])

        #expect(valuation.positions.map(\.coin.id) == ["a", "b", "c"])
    }

    // MARK: - 24h change

    @Test("The 24h figure is weighted by value, not averaged across coins")
    func change24hIsWeighted() {
        // A $9,900 position up 10 % and a $100 position down 50 %. A naive average of the
        // percentages says −20 %; weighted by value it is close to +9 %.
        let valuation = PortfolioValuation(positions: [
            position(amount: 1, buyPrice: 0, currentPrice: 9_900, change24hPct: 10),
            position(amount: 1, buyPrice: 0, currentPrice: 100, change24hPct: -50)
        ])

        #expect(valuation.change24hPct > 8)
        #expect(valuation.change24hPct < 10)
    }

    @Test("A single position's 24h change is the portfolio's")
    func singlePositionChange() {
        let valuation = PortfolioValuation(positions: [
            position(amount: 3, buyPrice: 0, currentPrice: 110, change24hPct: 10)
        ])

        #expect(abs(valuation.change24hPct - 10) < 0.001)
    }

    @Test("A flat market gives a flat portfolio")
    func flatMarket() {
        let valuation = PortfolioValuation(positions: [
            position(amount: 1, buyPrice: 50, currentPrice: 100, change24hPct: 0),
            position(amount: 2, buyPrice: 10, currentPrice: 20, change24hPct: 0)
        ])

        #expect(abs(valuation.change24hPct) < 0.001)
    }

    @Test("A coin reported down 100 % does not wreck the total")
    func impossibleChangeIsSurvivable() {
        // price ÷ (1 + change/100) divides by zero at −100 %. The position is treated as
        // unchanged rather than allowed to produce an infinite "value then".
        let valuation = PortfolioValuation(positions: [
            position(amount: 1, buyPrice: 0, currentPrice: 100, change24hPct: -100),
            position(amount: 1, buyPrice: 0, currentPrice: 110, change24hPct: 10)
        ])

        #expect(valuation.change24hPct.isFinite)
        #expect(valuation.change24hPct > 0)
        #expect(valuation.change24hPct < 10)
    }

    // MARK: - Allocation slices

    @Test("Slices are aggregated per coin, so one coin is one wedge")
    func slicesAggregateByCoin() {
        // Since 7A rows are one per coin already; the grouping stays a guarantee, so two positions of one
        // coin (a hand-built valuation) still draw one wedge.
        let bitcoin = Coin.fixture(id: "bitcoin", symbol: "btc", name: "Bitcoin", rank: 1)
        let valuation = PortfolioValuation(positions: [
            position(coin: bitcoin, amount: 1, buyPrice: 0, currentPrice: 300),
            position(coin: bitcoin, amount: 1, buyPrice: 0, currentPrice: 100),
            position(coin: .fixture(id: "solana", symbol: "sol", name: "Solana", rank: 2),
                     amount: 1, buyPrice: 0, currentPrice: 100)
        ])

        let slices = valuation.allocationSlices()
        #expect(slices.map(\.id) == ["bitcoin", "solana"])
        #expect(slices[0].value == 400)
        #expect(abs(slices[0].percentage - 80) < 0.001)
    }

    @Test("Percentages add up to a hundred")
    func percentagesSumToOneHundred() {
        let valuation = PortfolioValuation(positions: [
            position(coin: .fixture(id: "a", rank: 1), amount: 1, buyPrice: 0, currentPrice: 300),
            position(coin: .fixture(id: "b", rank: 2), amount: 1, buyPrice: 0, currentPrice: 200),
            position(coin: .fixture(id: "c", rank: 3), amount: 1, buyPrice: 0, currentPrice: 500)
        ])

        let total = valuation.allocationSlices().reduce(0.0) { $0 + $1.percentage }
        #expect(abs(total - 100) < 0.001)
    }

    @Test("Everything past the limit collapses into one Other wedge")
    func slicesCollapseTail() {
        let positions = (0..<10).map { index in
            position(
                coin: .fixture(id: "coin-\(index)", rank: index),
                amount: 1,
                buyPrice: 0,
                currentPrice: Decimal(100 - index)
            )
        }
        let slices = PortfolioValuation(positions: positions).allocationSlices(limit: 3)

        #expect(slices.count == 4)
        #expect(slices.last?.id == "other")
        #expect(abs(slices.reduce(0.0) { $0 + $1.percentage } - 100) < 0.001)
    }

    @Test("A portfolio smaller than the limit has no Other wedge")
    func noOtherWedgeWhenShort() {
        let valuation = PortfolioValuation(positions: [
            position(coin: .fixture(id: "a", rank: 1), amount: 1, buyPrice: 0, currentPrice: 10)
        ])

        #expect(valuation.allocationSlices(limit: 6).map(\.id) == ["a"])
    }
}

@Suite("Portfolio derivation")
struct PortfolioDerivationTests {

    private var snapshot: QuoteSnapshot {
        QuoteSnapshot.empty.advanced(to: TestMarket.quotes)
    }

    private func value(_ transactions: [Transaction], snapshot: QuoteSnapshot? = nil) -> PortfolioValuation {
        PortfolioViewModel.value(coins: TestMarket.coins, snapshot: snapshot ?? self.snapshot, transactions: transactions)
    }

    @Test("A purchase is joined to its coin and its live price")
    func joinsTransactions() throws {
        let valuation = value([.fixture(coinID: "bitcoin", amount: 2, price: 30_000)])

        let position = try #require(valuation.positions.first)
        #expect(position.coin.name == "Bitcoin")
        #expect(position.currentPrice == Decimal(string: "67240.50")!)
        #expect(position.currentValue == Decimal(string: "134481.00")!)
        #expect(position.costBasis == 60_000)
    }

    @Test("No transactions means an empty valuation, not a zeroed one")
    func noTransactions() {
        #expect(value([]).isEmpty)
    }

    @Test("A coin the market doesn't list is skipped, not valued at zero")
    func unknownCoinIsSkipped() {
        // Counting it as worthless would understate the total silently, which is worse than
        // omitting it.
        let valuation = value([
            .fixture(coinID: "bitcoin", amount: 1, price: 1),
            .fixture(coinID: "a-coin-that-left-the-market", amount: 5, price: 1)
        ])

        #expect(valuation.positions.count == 1)
        #expect(valuation.positions.first?.coin.id == "bitcoin")
    }

    @Test("A coin with no quote yet is skipped")
    func missingQuoteIsSkipped() {
        #expect(value([.fixture(coinID: "bitcoin", amount: 1, price: 1)], snapshot: .empty).positions.isEmpty)
    }

    @Test("Two purchases of the same coin are ONE row, costing both")
    func purchasesOfOneCoinAreOneRow() throws {
        let valuation = value([
            .fixture(coinID: "bitcoin", amount: 1, price: 20_000, executedAt: Date(timeIntervalSince1970: 1)),
            .fixture(coinID: "bitcoin", amount: 2, price: 60_000, executedAt: Date(timeIntervalSince1970: 2))
        ])

        #expect(valuation.positions.count == 1)
        let position = try #require(valuation.positions.first)
        #expect(position.amount == 3)
        #expect(position.costBasis == 140_000)
        #expect(position.transactions == 2)
    }

    @Test("A partial sale leaves the newer lot and books the profit (FIFO)")
    func partialSaleIsFifo() throws {
        let valuation = value([
            .fixture(coinID: "bitcoin", amount: 1, price: 30_000, executedAt: Date(timeIntervalSince1970: 1)),
            .fixture(coinID: "bitcoin", amount: 1, price: 40_000, executedAt: Date(timeIntervalSince1970: 2)),
            .fixture(coinID: "bitcoin", type: .sell, amount: Decimal(string: "1.5")!, price: 50_000, executedAt: Date(timeIntervalSince1970: 3))
        ])

        let position = try #require(valuation.positions.first)
        #expect(position.amount == Decimal(string: "0.5")!)
        // The 30,000 lot and half the 40,000 one were sold: cost 50,000, proceeds 75,000.
        #expect(position.costBasis == 20_000)
        #expect(position.realized == 25_000)
        #expect(valuation.totalRealized == 25_000)
    }

    @Test("A coin sold completely moves to the closed list with its profit")
    func soldOutIsClosed() throws {
        let valuation = value([
            .fixture(coinID: "solana", amount: 10, price: 100, executedAt: Date(timeIntervalSince1970: 1)),
            .fixture(coinID: "solana", type: .sell, amount: 10, price: 150, fee: 5, executedAt: Date(timeIntervalSince1970: 2))
        ])

        #expect(valuation.positions.isEmpty)
        let closed = try #require(valuation.closed.first)
        #expect(closed.coin.id == "solana")
        #expect(closed.realized == 495)
        #expect(!valuation.isEmpty)
    }

    @Test("Direction from the scan reaches the position, for the row flash")
    func directionReachesPosition() throws {
        let moved = snapshot.advanced(to: [
            "bitcoin": Quote.fixture(coinID: "bitcoin", price: Decimal(string: "70000")!)
        ])
        let valuation = value([.fixture(coinID: "bitcoin", amount: 1, price: 1)], snapshot: moved)

        #expect(try #require(valuation.positions.first).direction == .up)
    }

    @Test("A euro purchase costs its euros, shown in euros, and is priced at today's rate")
    func euroPurchaseInEuros() throws {
        let rates = ExchangeRates(byDay: [
            "2026-03-02": [.eur: Decimal(string: "0.8")!],
            "2026-12-11": [.eur: Decimal(string: "0.9")!]
        ])
        let euros = DisplayCurrency.of(.eur, rates: rates)
        let valuation = PortfolioViewModel.value(
            coins: TestMarket.coins,
            snapshot: snapshot,
            transactions: [.fixture(coinID: "solana", amount: 10, price: 100, currency: .eur, usdRate: Decimal(string: "0.8")!, rateDay: "2026-03-02")],
            rates: rates,
            currency: euros
        )

        let position = try #require(valuation.positions.first)
        #expect(position.costBasis == 1_000) // what was typed, not re-converted at today's rate
        #expect(position.currentPrice == Decimal(string: "148.92")! * Decimal(string: "0.9")!)
    }

    @Test("Shown in dollars, a euro purchase costs its dollars ON ITS DAY")
    func euroPurchaseInDollars() throws {
        let valuation = PortfolioViewModel.value(
            coins: TestMarket.coins,
            snapshot: snapshot,
            transactions: [.fixture(coinID: "solana", amount: 10, price: 80, currency: .eur, usdRate: Decimal(string: "0.8")!, rateDay: "2026-03-02")],
            rates: .empty,
            currency: .usd
        )

        // 800 EUR / 0.8 = 1,000 USD.
        #expect(try #require(valuation.positions.first).costBasis == 1_000)
        #expect(!valuation.hasMissingRates)
    }

    @Test("An unknown rate counts 1:1 and says so")
    func missingRateIsFlagged() throws {
        let valuation = PortfolioViewModel.value(
            coins: TestMarket.coins,
            snapshot: snapshot,
            transactions: [.fixture(coinID: "solana", amount: 1, price: 100, currency: .gbp)],
            rates: .empty,
            currency: .usd
        )

        #expect(try #require(valuation.positions.first).costBasis == 100)
        #expect(valuation.hasMissingRates)
    }
}
