//
//  FxRateRecord.swift
//  CryptoTracker
//
//  Phase 7A: one exchange rate on one day.
//

import Foundation
import SwiftData

/// "On 2026-12-11, 1 USD = 0.92421 EUR". Stored so a euro purchase from last March converts with last March's
/// rate offline, forever after: an old day's rates never change, so a day once stored is never fetched again.
@Model
final class FxRateRecord {
    /// "2026-12-11|EUR": one row per day and currency.
    @Attribute(.unique) var key: String
    var day: String
    var currency: String
    var rate: Decimal

    init(day: String, currency: String, rate: Decimal) {
        self.key = "\(day)|\(currency)"
        self.day = day
        self.currency = currency
        self.rate = rate
    }
}
