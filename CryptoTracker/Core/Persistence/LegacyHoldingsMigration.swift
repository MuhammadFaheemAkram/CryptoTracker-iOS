//
//  LegacyHoldingsMigration.swift
//  CryptoTracker
//
//  Phase 7A: holdings become transactions.
//

import Foundation
import SwiftData

/// Before 7A the portfolio was holdings ("0.5 BTC, bought at 58,000 on 3 Dec"). Since 7A it's a ledger. Each
/// holding is exactly one purchase, so the move is lossless: a BUY of the same amount at the same price on the
/// same date, with **the holding's own id** (so if the app is killed halfway, running again can't duplicate
/// anything, and the server's import rule "a holding keeps its id" holds).
///
/// **Currency: USD.** Before 7A, prices were dollars shown with the chosen currency's symbol, so every number
/// a person typed was in dollars, whatever symbol was on the screen (API_CONTRACT.md says so too).
///
/// Every new transaction is `pendingCreate`: it goes to the account at the first sign-in.
nonisolated enum LegacyHoldingsMigration {

    /// Returns how many holdings were moved. Safe to call on every launch: with no holdings left, it's a
    /// single empty fetch.
    @discardableResult
    static func run(in context: ModelContext, now: Date = .now) throws -> Int {
        let holdings = try context.fetch(FetchDescriptor<HoldingRecord>())
        guard !holdings.isEmpty else { return 0 }
        let existing = Set(try context.fetch(FetchDescriptor<TransactionRecord>()).map(\.id))
        for holding in holdings {
            if !existing.contains(holding.id) {
                context.insert(TransactionRecord(
                    id: holding.id,
                    coinID: holding.coinID,
                    type: TransactionType.buy.rawValue,
                    amount: holding.amount,
                    price: holding.buyPrice,
                    fee: 0,
                    currency: Currency.usd.code,
                    executedAt: holding.addedAt,
                    note: nil,
                    usdRate: 1,
                    rateDay: PortfolioCalculator.utcDay(holding.addedAt),
                    syncState: .pendingCreate,
                    changedAt: now
                ))
            }
            context.delete(holding)
        }
        // One save for both halves: either every holding became a transaction, or nothing changed.
        try context.save()
        return holdings.count
    }
}
