//
//  ExchangeRates.swift
//  CryptoTracker
//
//  Phase 7A: real currency conversion.
//

import Foundation

/// The exchange rates the phone knows: 1 USD = rate × currency, per day.
///
/// Until 7A, choosing EUR only changed the symbol: a dollar price was printed as euros, 7 % too high (28 % in
/// pounds). Now the server sends the European Central Bank's daily rates (`GET /v1/fx`) and every amount is
/// really converted.
///
/// Two kinds of rate are needed, and the difference is the whole lesson:
///
/// - **Today's rate** values what you hold: a bitcoin is worth `price × rate` now.
/// - **Each transaction's own day's rate** converts what you paid. Someone who paid 40,000 EUR sees a cost of
///   40,000 EUR, not a number that moves with the dollar every day. (The server does the same.)
///
/// Think of a travel journal with receipts in several currencies: each receipt is converted at the rate of
/// the day it was paid, but "what is my wallet worth now" uses today's rate.
nonisolated struct ExchangeRates: Sendable, Equatable {
    /// Day ("2026-12-11") → currency → rate. The day is the one the rates are IN FORCE on: asking for a
    /// Sunday gives Friday's rates, stored under Sunday.
    var byDay: [String: [Currency: Decimal]] = [:]
    /// The newest day the phone has. ISO dates sort as text, so it's simply the largest key.
    var latestDay: String?
    /// The newest rates are more than 5 days old (the server can't reach the ECB).
    var stale = false

    static let empty = ExchangeRates()

    init(byDay: [String: [Currency: Decimal]] = [:], latestDay: String? = nil, stale: Bool = false) {
        self.byDay = byDay
        self.latestDay = latestDay ?? byDay.keys.max()
        self.stale = stale
    }

    /// Today's rate: exactly 1 for USD, nil when no rate has ever been loaded.
    func latest(_ currency: Currency) -> Decimal? {
        if currency == .usd { return 1 }
        guard let latestDay else { return nil }
        return byDay[latestDay]?[currency]
    }

    /// `currency`'s rate in force on `day`. Exactly 1 for USD.
    ///
    /// That day when the phone has it; otherwise the nearest EARLIER day it has (rates change once a business
    /// day, so that is usually right, and the exact day is fetched soon after); otherwise the earliest it has.
    /// Nil only when the phone has no rate for `currency` at all.
    func on(_ day: String, _ currency: Currency) -> Decimal? {
        if currency == .usd { return 1 }
        if let exact = byDay[day]?[currency] { return exact }
        let days = byDay.filter { $0.value[currency] != nil }.keys.sorted()
        guard let chosen = days.last(where: { $0 < day }) ?? days.first else { return nil }
        return byDay[chosen]?[currency]
    }

    /// The currencies with a known rate today: what the transaction editor offers. USD always.
    var knownCurrencies: [Currency] {
        Currency.allCases.filter { latest($0) != nil }
    }

    /// The factor that turns money in `from` (on `day`) into `to`, the server's rule:
    ///
    /// ```text
    /// from == to     1, exactly what was typed
    /// to == USD      1 / usdRate
    /// otherwise      rate(to, that day) / usdRate
    /// ```
    ///
    /// `usdRate` is the transaction's own (the server's, once synced). Nil when a rate is unknown.
    func factor(from: Currency, usdRate: Decimal?, day: String, to: Currency) -> Decimal? {
        if from == to { return 1 }
        guard let fromRate = usdRate ?? on(day, from), fromRate != 0 else { return nil }
        if to == .usd { return DecimalMath.divide(1, fromRate) }
        guard let toRate = on(day, to) else { return nil }
        return DecimalMath.divide(toRate, fromRate)
    }
}

/// The currency the person chose, and the rate that converts dollars into it.
///
/// When the chosen currency has no rate yet (a first start without a network), prices stay in dollars and
/// say so (`isFallback`): showing euros without a rate is exactly the bug 7A removes.
nonisolated struct DisplayCurrency: Sendable, Equatable {
    /// The currency the amounts are IN (USD when falling back).
    let currency: Currency
    /// 1 USD = rate × currency.
    let rate: Decimal
    /// The person chose another currency, but its rate isn't known yet: these are dollars.
    var isFallback = false

    static let usd = DisplayCurrency(currency: .usd, rate: 1)

    /// The ISO code for the format style.
    var code: String { currency.code }

    /// A dollar amount from the market, in this currency.
    func fromUSD(_ usd: Decimal) -> Decimal {
        rate == 1 ? usd : usd * rate
    }

    static func of(_ chosen: Currency, rates: ExchangeRates) -> DisplayCurrency {
        guard let rate = rates.latest(chosen) else {
            return DisplayCurrency(currency: .usd, rate: 1, isFallback: chosen != .usd)
        }
        return DisplayCurrency(currency: chosen, rate: rate)
    }
}
