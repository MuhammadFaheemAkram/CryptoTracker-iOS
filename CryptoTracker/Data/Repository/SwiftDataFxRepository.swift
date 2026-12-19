//
//  SwiftDataFxRepository.swift
//  CryptoTracker
//
//  Phase 7A: exchange rates from the server, kept in SwiftData.
//

import Combine
import Foundation
import SwiftData

/// Two jobs (Android's `FxRepositoryImpl`):
///
/// 1. **Today's rates** (`refreshLatest`): the ECB publishes once a business day, so this is cheap to ask
///    for at launch and on resume.
/// 2. **Each transaction's day** (`ensureDays`): a day the phone doesn't have yet is fetched once with
///    `GET /v1/fx?date=`. Old days never change, so a stored day is never asked for again. That is what lets
///    a euro purchase from last March convert with last March's rate, offline, forever after.
///
/// Failures are quiet: the portfolio falls back to the nearest day it has (`ExchangeRates.on`), and the next
/// launch tries again.
@MainActor
final class SwiftDataFxRepository: FxRepository {
    private let container: ModelContainer
    private let context: ModelContext
    private let service: MarketService
    private let subject: CurrentValueSubject<ExchangeRates, Never>
    /// The newest rates are more than 5 days old: only the server knows, so it's kept from its last answer.
    private var stale = false
    /// One fetch at a time: a burst of new ledger days must not ask for the same day twice.
    private var isFetching = false
    private var queuedDays: Set<String> = []

    init(container: ModelContainer, service: MarketService) {
        self.container = container
        self.context = container.mainContext
        self.service = service
        self.subject = CurrentValueSubject(.empty)
        publish()
    }

    var rates: AnyPublisher<ExchangeRates, Never> { subject.removeDuplicates().eraseToAnyPublisher() }
    var current: ExchangeRates { subject.value }

    func refreshLatest() async {
        guard let answer = try? await service.fx(date: nil), let day = answer.date else { return }
        stale = answer.stale ?? false
        store(day: day, answer: answer)
    }

    func ensureDays(_ days: Set<String>) async {
        queuedDays.formUnion(days)
        guard !isFetching else { return } // the running loop picks the new days up
        isFetching = true
        defer { isFetching = false }
        while true {
            let have = Set(current.byDay.keys)
            // A future day (a phone clock ahead of UTC) is a 422: wait for it to be a real day.
            let today = PortfolioCalculator.utcDay(.now)
            guard let day = queuedDays.subtracting(have).filter({ $0 <= today }).min() else { break }
            queuedDays.remove(day)
            guard let answer = try? await service.fx(date: day) else { continue }
            // Stored under the day ASKED for: those are the rates in force that day (a Sunday holds Friday's),
            // which is exactly what the conversion needs.
            store(day: day, answer: answer)
        }
        queuedDays.removeAll()
    }

    private func store(day: String, answer: FxRatesDTO) {
        let rates = CoinMapper.rates(from: answer)
        guard !rates.isEmpty else { return }
        for (currency, rate) in rates {
            let key = "\(day)|\(currency.code)"
            var descriptor = FetchDescriptor<FxRateRecord>(predicate: #Predicate { $0.key == key })
            descriptor.fetchLimit = 1
            if let existing = try? context.fetch(descriptor).first {
                existing.rate = rate
            } else {
                context.insert(FxRateRecord(day: day, currency: currency.code, rate: rate))
            }
        }
        try? context.save()
        publish()
    }

    private func publish() {
        let rows = (try? context.fetch(FetchDescriptor<FxRateRecord>())) ?? []
        var byDay: [String: [Currency: Decimal]] = [:]
        for row in rows {
            guard let currency = Currency.from(code: row.currency) else { continue }
            byDay[row.day, default: [:]][currency] = row.rate
        }
        subject.send(ExchangeRates(byDay: byDay, stale: stale))
    }
}
