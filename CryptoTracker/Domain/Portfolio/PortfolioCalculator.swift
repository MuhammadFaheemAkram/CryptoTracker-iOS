//
//  PortfolioCalculator.swift
//  CryptoTracker
//
//  Phase 7A: transactions + prices + exchange rates → the valued portfolio.
//

import Foundation

/// Pure: no SwiftData, no network, no clock, so every case is a plain test.
///
/// Each transaction's money is converted into the display currency with ITS OWN day's rate (the server's
/// `usdRate` once synced) BEFORE the FIFO replay: a purchase made in euros last March costs what it cost then,
/// not what those euros are worth today. That is the server's rule too, and `LedgerVectorsTests` checks the
/// two agree digit for digit. Android's `PortfolioCalculator.kt` is the same file in Kotlin.
nonisolated enum PortfolioCalculator {

    /// The transaction's UTC day, as the server dates its exchange rate ("2026-12-11").
    static func utcDay(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    /// Ledger entries in `currency`. A transaction whose rate isn't known is counted 1:1 and reported in the
    /// second value, so the screen can say the figures are approximate.
    static func entries(
        _ transactions: [Transaction],
        rates: ExchangeRates,
        currency: DisplayCurrency
    ) -> (entries: [Ledger.Entry], missingRates: Bool) {
        var missing = false
        let entries = transactions.map { transaction in
            let factor = rates.factor(
                from: transaction.currency,
                usdRate: transaction.usdRate,
                day: transaction.rateDay ?? utcDay(transaction.executedAt),
                to: currency.currency
            )
            if factor == nil { missing = true }
            return entry(transaction, factor: factor ?? 1)
        }
        return (entries, missing)
    }

    static func valuation(
        transactions: [Transaction],
        coins: [Coin],
        snapshot: QuoteSnapshot,
        rates: ExchangeRates,
        currency: DisplayCurrency
    ) -> PortfolioValuation {
        guard !transactions.isEmpty else { return .empty }
        let (entries, missing) = entries(transactions, rates: rates, currency: currency)
        let replayed: [Ledger.Position]
        do {
            replayed = try Ledger.replay(entries)
        } catch {
            // Can't happen with the editor's check and the server's, but a ledger that does go negative (data
            // from an older build) must not take the whole screen down: value what can be valued.
            replayed = replayLeniently(entries)
        }

        let catalogue = Dictionary(coins.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var open: [PortfolioPosition] = []
        var closed: [ClosedPosition] = []
        for position in replayed {
            // A coin the market no longer lists can't be priced: left out rather than valued at zero, which
            // would quietly subtract its whole cost from the profit (a wrong number, shown with confidence).
            guard let coin = catalogue[position.coinID] else { continue }
            if position.isOpen {
                guard let quote = snapshot.quotes[position.coinID] else { continue }
                open.append(PortfolioPosition(
                    coin: coin,
                    amount: position.amount,
                    costBasis: position.costBasis,
                    realized: position.realized,
                    currentPrice: currency.fromUSD(quote.price),
                    change24hPct: quote.change24hPct,
                    direction: snapshot.direction(for: position.coinID),
                    transactions: position.transactions
                ))
            } else {
                closed.append(ClosedPosition(coin: coin, realized: position.realized, transactions: position.transactions))
            }
        }
        return PortfolioValuation(positions: open, closed: closed, currency: currency, hasMissingRates: missing)
    }

    /// The editor's balance check: would the ledger, with `candidate` added (or replacing the transaction with
    /// the same id), ever sell more of the coin than was held at that moment? The problem, or nil when it's
    /// fine. Amounts only: exchange rates don't matter for "how many coins".
    static func oversold(existing: [Transaction], candidate: Transaction) -> Ledger.Oversold? {
        let ledger = existing.filter { $0.coinID == candidate.coinID && $0.id != candidate.id } + [candidate]
        do {
            try Ledger.checkBalances(ledger.map { entry($0, factor: 1) })
            return nil
        } catch let oversold as Ledger.Oversold {
            return oversold
        } catch {
            return nil
        }
    }

    /// The same check for a DELETE: removing a purchase a later sale needed is refused too.
    static func oversoldWithout(existing: [Transaction], removing id: UUID) -> Ledger.Oversold? {
        guard let removed = existing.first(where: { $0.id == id }) else { return nil }
        let ledger = existing.filter { $0.coinID == removed.coinID && $0.id != id }
        do {
            try Ledger.checkBalances(ledger.map { entry($0, factor: 1) })
            return nil
        } catch let oversold as Ledger.Oversold {
            return oversold
        } catch {
            return nil
        }
    }

    /// As much of the ledger as replays: each coin on its own; a coin that oversells is left out.
    private static func replayLeniently(_ entries: [Ledger.Entry]) -> [Ledger.Position] {
        Dictionary(grouping: entries, by: \.coinID).values.compactMap { coinEntries in
            try? Ledger.replay(coinEntries).first
        }
    }

    private static func entry(_ transaction: Transaction, factor: Decimal) -> Ledger.Entry {
        Ledger.Entry(
            id: transaction.id.uuidString.lowercased(),
            coinID: transaction.coinID,
            type: transaction.type,
            amount: transaction.amount,
            price: transaction.price,
            fee: transaction.fee,
            executedAt: transaction.executedAt,
            factor: factor
        )
    }
}
