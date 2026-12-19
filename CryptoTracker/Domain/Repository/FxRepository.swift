//
//  FxRepository.swift
//  CryptoTracker
//
//  Phase 7A: exchange rates.
//

import Combine
import Foundation

@MainActor
protocol FxRepository: AnyObject {
    /// Every rate the phone has, republished when a fetch adds some.
    var rates: AnyPublisher<ExchangeRates, Never> { get }
    var current: ExchangeRates { get }

    /// Today's rates (`GET /v1/fx`): at launch, on coming back to the app, when the currency changes.
    func refreshLatest() async

    /// Makes sure each of these days ("2026-12-11") is stored, fetching the missing ones once.
    func ensureDays(_ days: Set<String>) async
}
