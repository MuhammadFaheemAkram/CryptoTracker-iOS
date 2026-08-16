//
//  HoldingRecord.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftData

/// One holding, as stored on disk.
///
/// Named `HoldingRecord` rather than `Holding` because the domain owns that name. Same
/// split as `WatchItem` and `Watchlist`: the storage type mirrors the schema, the domain
/// type mirrors the problem, and a mapper sits between them so a migration never reaches
/// the rest of the app.
///
/// `amount` and `buyPrice` are `Decimal`. SwiftData stores them as decimals rather than
/// doubles, which matters here more than anywhere else in the app — this is the number a
/// user typed and expects to see again exactly.
@Model
final class HoldingRecord {
    /// Stable across edits, so a row keeps its identity when its amount changes.
    @Attribute(.unique) var id: UUID

    var coinID: String
    var amount: Decimal
    /// Price per coin at purchase. Zero is allowed — an airdrop has no cost basis.
    var buyPrice: Decimal
    var addedAt: Date

    init(
        id: UUID = UUID(),
        coinID: String,
        amount: Decimal,
        buyPrice: Decimal,
        addedAt: Date = .now
    ) {
        self.id = id
        self.coinID = coinID
        self.amount = amount
        self.buyPrice = buyPrice
        self.addedAt = addedAt
    }
}
