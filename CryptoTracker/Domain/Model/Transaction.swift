//
//  Transaction.swift
//  CryptoTracker
//
//  Phase 7A: the portfolio becomes a ledger.
//

import Foundation

/// What happened to a coin: bought, sold, or received.
///
/// Phase 5 stored *holdings* ("0.5 BTC, bought at 58,000"), which can't answer "what did I make when I sold?".
/// 7A makes the portfolio a ledger like the server's: every buy, sale and transfer is kept, and positions,
/// cost basis and profit are computed from it (FIFO, `Ledger`). The same ledger gives the same numbers on this
/// phone, on Android and on the server.
nonisolated enum TransactionType: String, CaseIterable, Identifiable, Sendable {
    // Raw values are the API's names, so the wire and the store agree.
    case buy = "BUY"
    case sell = "SELL"
    /// Coins received: an airdrop, a gift, from another wallet. `price` is what they were worth (0 is fine).
    case transferIn = "TRANSFER_IN"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .buy: "Buy"
        case .sell: "Sell"
        case .transferIn: "Transfer in"
        }
    }

    /// "Bought", for history rows and messages.
    var verb: String {
        switch self {
        case .buy: "Bought"
        case .sell: "Sold"
        case .transferIn: "Received"
        }
    }

    /// Coins coming in open a FIFO lot; a sale takes from the oldest lots.
    var isInflow: Bool { self != .sell }

    /// Falls back to `.buy` rather than failing: a type a newer server adds must not crash a list.
    static func from(apiName: String) -> TransactionType {
        TransactionType(rawValue: apiName) ?? .buy
    }
}

/// One ledger entry.
///
/// - `id` is made on the phone when the person taps Save, and kept: a retried upload sends the same id, so the
///   server never stores it twice.
/// - `price` is per coin, in `currency`.
/// - `usdRate`: 1 USD = usdRate × currency on `rateDay` ("2026-12-11"). The server's once synced; until then
///   the phone fills in the rate it knows, so an unsynced euro purchase can already be converted. Nil only
///   when no rate was known at all.
/// - `isPending`: changed on this phone and not yet confirmed by the server (or never sent, signed out).
nonisolated struct Transaction: Identifiable, Sendable, Equatable {
    let id: UUID
    let coinID: String
    var type: TransactionType
    var amount: Decimal
    var price: Decimal
    var fee: Decimal = 0
    var currency: Currency = .usd
    var executedAt: Date
    var note: String?
    var usdRate: Decimal?
    var rateDay: String?
    var isPending = false

    /// What was paid or received before fees, in `currency`.
    var total: Decimal { price * amount }
}
