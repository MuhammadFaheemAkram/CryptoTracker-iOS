//
//  TransactionRecord.swift
//  CryptoTracker
//
//  Phase 7A: one ledger entry, as stored.
//

import Foundation
import SwiftData

/// The stored form of `Transaction`. Money is `Decimal` (exact, like `HoldingRecord` before it); the type and
/// currency are their API codes ("SELL", "EUR"), so the store and the wire spell them the same way.
@Model
final class TransactionRecord {
    /// Made on the phone when the person taps Save, and kept: the server stores it under the same id, so a
    /// retried upload can never create a second copy.
    @Attribute(.unique) var id: UUID
    var coinID: String
    var type: String
    var amount: Decimal
    /// Per coin, in `currency`.
    var price: Decimal
    var fee: Decimal
    var currency: String
    var executedAt: Date
    var note: String?
    /// 1 USD = usdRate × currency, on `rateDay`. The server's once synced; until then the phone's own.
    var usdRate: Decimal?
    var rateDay: String?
    /// `SyncState`'s raw value.
    var syncStateRaw: String
    /// The last local change. The sync stores the server's answer only if this is unchanged since it sent the
    /// row: an edit made while the request was on its way must not be overwritten by the older answer.
    var changedAt: Date

    init(
        id: UUID,
        coinID: String,
        type: String,
        amount: Decimal,
        price: Decimal,
        fee: Decimal,
        currency: String,
        executedAt: Date,
        note: String?,
        usdRate: Decimal?,
        rateDay: String?,
        syncState: SyncState,
        changedAt: Date
    ) {
        self.id = id
        self.coinID = coinID
        self.type = type
        self.amount = amount
        self.price = price
        self.fee = fee
        self.currency = currency
        self.executedAt = executedAt
        self.note = note
        self.usdRate = usdRate
        self.rateDay = rateDay
        self.syncStateRaw = syncState.rawValue
        self.changedAt = changedAt
    }

    var syncState: SyncState {
        get { SyncState(rawValue: syncStateRaw) ?? .pendingCreate }
        set { syncStateRaw = newValue.rawValue }
    }
}
