//
//  Holding.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// A quantity of one coin, bought at one price.
///
/// Deliberately unaware of what the coin is currently worth. A holding is a fact the user
/// entered and the app stores; its value is a *derivation* of that fact and the live price,
/// and it belongs in `PortfolioPosition`. Keeping them apart is what lets the portfolio
/// revalue on every tick without touching the store.
struct Holding: Identifiable, Sendable, Equatable {
    let id: UUID
    let coinID: String
    var amount: Decimal
    /// Price per coin at purchase. Zero is legitimate — an airdrop or a gift has no cost.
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

    var costBasis: Decimal { amount * buyPrice }
}
