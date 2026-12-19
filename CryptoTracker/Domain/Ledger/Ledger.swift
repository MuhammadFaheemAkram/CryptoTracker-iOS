//
//  Ledger.swift
//  CryptoTracker
//
//  Phase 7A: the portfolio's arithmetic, a Swift copy of the server's `app/domain/ledger.py`.
//

import Foundation

/// FIFO over a ledger, digit for digit with the server (and with Android's `Ledger.kt`).
///
/// ### Why a copy
/// The phone values the portfolio itself: offline, signed out, and on every price tick. If its arithmetic
/// differed from the server's by one rounding rule, the same ledger would show one profit here and another on
/// Android. So this is a port, and `LedgerVectorsTests` replays 312 ledgers that the PYTHON code computed and
/// demands the same digits to the 18 decimal places the API carries.
///
/// ### FIFO: first in, first out
/// Every BUY or TRANSFER_IN opens a LOT ("0.5 BTC that cost 20,010, fee included"). A SELL takes coins from
/// the OLDEST lots first:
///
/// ```text
/// BUY  1 BTC at 30,000      lots: [1 @ 30,000]
/// BUY  1 BTC at 40,000      lots: [1 @ 30,000, 1 @ 40,000]
/// SELL 1.5 BTC at 50,000    takes the 30,000 lot and half the 40,000 one
///                           cost of what was sold = 30,000 + 20,000 = 50,000
///                           proceeds 75,000 → REALISED profit 25,000
///                           left: [0.5 costing 20,000]: average 40,000
/// ```
///
/// Fees: a buy's fee is part of what the coins cost; a sale's fee lowers what it brought in.
///
/// Replay order: by time; at the same instant coins coming in before coins going out (a buy and a sale entered
/// in the same minute must not fail as an oversell), then by id, so the order is the same on every device.
///
/// Never below zero, at any moment: a sale of more than was held THEN is refused (`Oversold`), even if a later
/// buy would cover it. The editor checks this before saving, with the same function the server uses.
///
/// ### Precision
/// The server computes with 80 significant digits, rounding half to even, on every operation. Swift's
/// `Decimal` holds 38, which is exact for the 20 digits before and 18 after the point the API allows, as long
/// as no single intermediate value needs more; the vectors test is the proof. Every operation here rounds
/// half to even (`.bankers`) through `DecimalMath`, because Swift's `+ - * /` round with `.plain` (half away
/// from zero) and would disagree with the server on exact halves.
nonisolated enum Ledger {

    /// One transaction, as the arithmetic needs it. Money is converted with `factor` inside the replay.
    struct Entry: Sendable, Equatable {
        let id: String
        let coinID: String
        let type: TransactionType
        /// Coins, > 0.
        let amount: Decimal
        /// Per coin, in the transaction's own currency.
        let price: Decimal
        /// In the transaction's own currency.
        let fee: Decimal
        let executedAt: Date
        /// Turns the transaction's currency into the report currency (`ExchangeRates.factor`).
        var factor: Decimal = 1
    }

    /// What the coins still held cost, per lot.
    struct Lot: Sendable, Equatable {
        let entryID: String
        let amount: Decimal
        let cost: Decimal
    }

    /// One coin after the replay. Money in the report currency.
    struct Position: Sendable, Equatable {
        let coinID: String
        let amount: Decimal
        /// Profit already made by sales: proceeds minus what the sold coins cost.
        let realized: Decimal
        let lots: [Lot]
        let transactions: Int

        /// What the coins still held cost (the open lots).
        var costBasis: Decimal { lots.reduce(Decimal.zero) { DecimalMath.add($0, $1.cost) } }

        /// Cost basis per coin; nil once nothing is held (a closed position).
        var averageCost: Decimal? { amount == 0 ? nil : DecimalMath.divide(costBasis, amount) }

        var isOpen: Bool { amount > 0 }
    }

    /// A sale of more coins than were held at that moment.
    struct Oversold: Error, Sendable, Equatable {
        let coinID: String
        let entryID: String
        let executedAt: Date
        let held: Decimal
        let selling: Decimal

        var shortBy: Decimal { DecimalMath.subtract(selling, held) }
    }

    /// The replay order: time, then inflows first, then id.
    static func inReplayOrder(_ a: Entry, _ b: Entry) -> Bool {
        if a.executedAt != b.executedAt { return a.executedAt < b.executedAt }
        if a.type.isInflow != b.type.isInflow { return a.type.isInflow }
        return a.id < b.id
    }

    /// Every transaction in replay order → one position per coin, in the order coins first appear.
    /// Throws `Oversold` at the first sale that takes more than was held.
    static func replay(_ entries: [Entry]) throws -> [Position] {
        var order: [String] = []
        var states: [String: State] = [:]
        for entry in entries.sorted(by: inReplayOrder) {
            if states[entry.coinID] == nil {
                order.append(entry.coinID)
                states[entry.coinID] = State()
            }
            var state = states[entry.coinID]!
            state.transactions += 1
            if entry.type.isInflow {
                // (price × amount + fee) × factor, each step rounded like the server's context does.
                let cost = DecimalMath.multiply(
                    DecimalMath.add(DecimalMath.multiply(entry.price, entry.amount), entry.fee),
                    entry.factor
                )
                state.lots.append(Lot(entryID: entry.id, amount: entry.amount, cost: cost))
                state.amount = DecimalMath.add(state.amount, entry.amount)
            } else {
                try sell(&state, entry)
            }
            states[entry.coinID] = state
        }
        return order.map { coinID in
            let state = states[coinID]!
            return Position(coinID: coinID, amount: state.amount, realized: state.realized, lots: state.lots, transactions: state.transactions)
        }
    }

    /// Throws `Oversold` if the ledger ever goes below zero.
    static func checkBalances(_ entries: [Entry]) throws {
        _ = try replay(entries)
    }

    private static func sell(_ state: inout State, _ entry: Entry) throws {
        if entry.amount > state.amount {
            throw Oversold(coinID: entry.coinID, entryID: entry.id, executedAt: entry.executedAt, held: state.amount, selling: entry.amount)
        }
        var remaining = entry.amount
        var soldCost = Decimal.zero
        while remaining > 0 {
            let lot = state.lots[0]
            if lot.amount <= remaining {
                soldCost = DecimalMath.add(soldCost, lot.cost)
                remaining = DecimalMath.subtract(remaining, lot.amount)
                state.lots.removeFirst()
            } else {
                // Python: part = lot.cost * remaining / lot.amount (two operations, two roundings).
                let part = DecimalMath.divide(DecimalMath.multiply(lot.cost, remaining), lot.amount)
                state.lots[0] = Lot(
                    entryID: lot.entryID,
                    amount: DecimalMath.subtract(lot.amount, remaining),
                    cost: DecimalMath.subtract(lot.cost, part)
                )
                soldCost = DecimalMath.add(soldCost, part)
                remaining = 0
            }
        }
        let proceeds = DecimalMath.multiply(
            DecimalMath.subtract(DecimalMath.multiply(entry.price, entry.amount), entry.fee),
            entry.factor
        )
        state.realized = DecimalMath.subtract(DecimalMath.add(state.realized, proceeds), soldCost)
        state.amount = DecimalMath.subtract(state.amount, entry.amount)
    }

    /// Rounded to the 18 decimal places the API carries, half to even: the server's `money()`. For comparing
    /// with the server's figures, never in the middle of the arithmetic.
    static func money(_ value: Decimal) -> Decimal {
        DecimalMath.rounded(value, scale: 18)
    }

    /// The shortest exact text, as the server writes money: "40000", "0.5", never "4E+4" and never "65000.50".
    /// `Decimal`'s own description already drops trailing zeros and never uses an exponent, always with a dot.
    static func text(_ value: Decimal) -> String {
        value == 0 ? "0" : value.description
    }

    private struct State {
        var amount = Decimal.zero
        var realized = Decimal.zero
        var lots: [Lot] = []
        var transactions = 0
    }
}

/// `Decimal` arithmetic that rounds HALF TO EVEN, like the server.
///
/// Swift's operators call the same `NSDecimal…` functions with `.plain` rounding (half away from zero). On
/// most values the two agree; on an exact half in the 38th digit they don't, and a ledger port that "almost
/// always" agrees is the kind of bug that surfaces as a one-cent difference between two phones.
nonisolated enum DecimalMath {
    static func add(_ a: Decimal, _ b: Decimal) -> Decimal { apply(a, b, NSDecimalAdd) }
    static func subtract(_ a: Decimal, _ b: Decimal) -> Decimal { apply(a, b, NSDecimalSubtract) }
    static func multiply(_ a: Decimal, _ b: Decimal) -> Decimal { apply(a, b, NSDecimalMultiply) }
    static func divide(_ a: Decimal, _ b: Decimal) -> Decimal { apply(a, b, NSDecimalDivide) }

    /// Rounded to `scale` decimal places, half to even.
    static func rounded(_ value: Decimal, scale: Int) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, .bankers)
        return result
    }

    private typealias Operation = (
        UnsafeMutablePointer<Decimal>, UnsafePointer<Decimal>, UnsafePointer<Decimal>, NSDecimalNumber.RoundingMode
    ) -> NSDecimalNumber.CalculationError

    private static func apply(_ a: Decimal, _ b: Decimal, _ operation: Operation) -> Decimal {
        var left = a
        var right = b
        var result = Decimal()
        _ = operation(&result, &left, &right, .bankers)
        return result
    }
}
