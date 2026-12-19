//
//  ExchangeRatesTests.swift
//  CryptoTrackerTests
//
//  Phase 7A: the currency rules, the server's, on the phone.
//

import Foundation
import Testing
@testable import CryptoTracker

@Suite("Exchange rates")
struct ExchangeRatesTests {

    private let rates = ExchangeRates(byDay: [
        "2026-12-09": [.eur: Decimal(string: "0.9")!],
        "2026-12-11": [.eur: Decimal(string: "0.92421")!, .gbp: Decimal(string: "0.77177")!]
    ])

    @Test("USD is exactly 1 on any day, even with no rates at all")
    func usdIsOne() {
        #expect(ExchangeRates.empty.latest(.usd) == 1)
        #expect(ExchangeRates.empty.on("1999-01-01", .usd) == 1)
    }

    @Test("Today's rate is the newest day's")
    func latest() {
        #expect(rates.latestDay == "2026-12-11")
        #expect(rates.latest(.eur) == Decimal(string: "0.92421")!)
        #expect(rates.latest(.jpy) == nil)
    }

    @Test("A day without a rate uses the nearest EARLIER one (a weekend uses Friday's)")
    func nearestEarlier() {
        #expect(rates.on("2026-12-10", .eur) == Decimal(string: "0.9")!)
        #expect(rates.on("2026-12-13", .gbp) == Decimal(string: "0.77177")!)
    }

    @Test("A day before every rate uses the earliest one, rather than none")
    func beforeEverything() {
        #expect(rates.on("2020-01-01", .eur) == Decimal(string: "0.9")!)
        #expect(rates.on("2020-01-01", .jpy) == nil)
    }

    @Test("The factor rule: same currency 1, to dollars 1/usdRate, else rate(to)/usdRate")
    func factor() {
        #expect(rates.factor(from: .eur, usdRate: Decimal(string: "0.8")!, day: "2026-12-11", to: .eur) == 1)
        #expect(rates.factor(from: .eur, usdRate: Decimal(string: "0.8")!, day: "2026-12-11", to: .usd) == Decimal(string: "1.25")!)
        // 100 GBP at 0.8/$ into euros at 0.92421/$: 0.92421 / 0.8.
        #expect(rates.factor(from: .gbp, usdRate: Decimal(string: "0.8")!, day: "2026-12-11", to: .eur) == Decimal(string: "1.1552625")!)
    }

    @Test("Without its own usdRate, a transaction uses that day's rate; without any, nil (not 1)")
    func factorWithoutOwnRate() {
        #expect(rates.factor(from: .eur, usdRate: nil, day: "2026-12-09", to: .usd) == DecimalMath.divide(1, Decimal(string: "0.9")!))
        #expect(rates.factor(from: .jpy, usdRate: nil, day: "2026-12-11", to: .usd) == nil)
        #expect(rates.factor(from: .usd, usdRate: 1, day: "2026-12-11", to: .jpy) == nil)
    }

    @Test("The editor offers USD plus every currency with a rate today")
    func knownCurrencies() {
        #expect(rates.knownCurrencies == [.usd, .eur, .gbp].sorted { Currency.allCases.firstIndex(of: $0)! < Currency.allCases.firstIndex(of: $1)! })
        #expect(ExchangeRates.empty.knownCurrencies == [.usd])
    }

    @Test("The chosen currency converts dollars at today's rate")
    func displayCurrency() {
        let euros = DisplayCurrency.of(.eur, rates: rates)
        #expect(euros.code == "EUR")
        #expect(!euros.isFallback)
        #expect(euros.fromUSD(100) == Decimal(string: "92.421")!)
    }

    @Test("A chosen currency without a rate falls back to dollars and says so")
    func fallback() {
        let yen = DisplayCurrency.of(.jpy, rates: rates)
        #expect(yen.code == "USD")
        #expect(yen.isFallback)
        #expect(yen.fromUSD(100) == 100)
        #expect(!DisplayCurrency.of(.usd, rates: .empty).isFallback)
    }
}

@Suite("Decimal arithmetic")
struct DecimalMathTests {

    @Test("Rounding to 18 places is half-even, the server's HALF_EVEN")
    func bankersRounding() {
        #expect(DecimalMath.rounded(Decimal(string: "0.0000000000000000025")!, scale: 18) == Decimal(string: "0.000000000000000002")!)
        #expect(DecimalMath.rounded(Decimal(string: "0.0000000000000000035")!, scale: 18) == Decimal(string: "0.000000000000000004")!)
    }

    @Test("Money text has no exponent and no trailing zeros; zero is \"0\"")
    func text() {
        #expect(Ledger.text(Decimal(string: "40000.000")!) == "40000")
        #expect(Ledger.text(Decimal(string: "0.50")!) == "0.5")
        #expect(Ledger.text(0) == "0")
        #expect(Ledger.text(Decimal(string: "0.000000000000000001")!) == "0.000000000000000001")
    }

    @Test("A third, three times, is not one: and the ledger knows it")
    func thirds() {
        let third = DecimalMath.divide(1, 3)
        #expect(DecimalMath.multiply(third, 3) != 1)
        #expect(Ledger.money(DecimalMath.multiply(third, 3)) == Decimal(string: "1")!)
    }
}
