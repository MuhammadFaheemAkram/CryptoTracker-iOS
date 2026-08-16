//
//  FormattingTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import Testing
@testable import CryptoTracker

/// Every case pins an explicit locale. Formatting that silently follows the test
/// machine's region is the classic source of a suite that passes locally and fails in CI.
@Suite("Money formatting")
struct MoneyFormatterTests {
    private let usd = Locale(identifier: "en_US")

    @Test("Prices at or above one dollar use two decimals")
    func standardPrice() {
        let price = MoneyFormatter.price(Decimal(string: "67240.5")!, code: "USD", locale: usd)
        #expect(price == "$67,240.50")
    }

    @Test("Sub-dollar prices widen to four decimals")
    func subDollarPrice() {
        let price = MoneyFormatter.price(Decimal(string: "0.045")!, code: "USD", locale: usd)
        #expect(price == "$0.0450")
    }

    @Test("Micro-cap prices widen to six decimals instead of rounding to zero")
    func microPrice() {
        let price = MoneyFormatter.price(Decimal(string: "0.0000241")!, code: "USD", locale: usd)
        #expect(price == "$0.000024")
    }

    @Test("Fraction digits are chosen from magnitude, not sign")
    func fractionDigitsIgnoreSign() {
        #expect(MoneyFormatter.fractionDigits(for: Decimal(string: "-0.004")!) == 6)
        #expect(MoneyFormatter.fractionDigits(for: Decimal(string: "-125.5")!) == 2)
        #expect(MoneyFormatter.fractionDigits(for: 0) == 2)
    }

    @Test("Two stablecoins either side of a dollar render at the same precision")
    func stablecoinsMatch() {
        // The magnitude threshold used to fall between them: 1.0002 took two decimals and
        // 0.9999 took four, so USDT and USDC looked like different kinds of asset.
        let above = MoneyFormatter.price(Decimal(string: "1.0002")!, code: "USD", locale: usd)
        let below = MoneyFormatter.price(Decimal(string: "0.9999")!, code: "USD", locale: usd)

        #expect(above == "$1.00")
        #expect(below == "$1.00")
    }

    @Test("A price genuinely below a dollar keeps its extra decimals")
    func subDollarKeepsPrecision() {
        #expect(MoneyFormatter.fractionDigits(for: Decimal(string: "0.5241")!) == 4)
        #expect(MoneyFormatter.fractionDigits(for: Decimal(string: "0.994")!) == 4)
    }

    @Test(
        "Large figures shorten with a unit suffix",
        arguments: [
            (Decimal(1_320_000_000_000), "$1.32T"),
            (Decimal(48_200_000_000), "$48.20B"),
            (Decimal(7_400_000), "$7.40M"),
            (Decimal(2_500), "$2.50K"),
            (Decimal(842), "$842.00")
        ]
    )
    func compactFigures(value: Decimal, expected: String) {
        #expect(MoneyFormatter.compact(value, code: "USD", locale: usd) == expected)
    }

    @Test("Profit and loss always carries an explicit sign")
    func signedValues() {
        #expect(MoneyFormatter.signed(Decimal(string: "1204.3")!, code: "USD", locale: usd) == "+$1,204.30")
        #expect(MoneyFormatter.signed(Decimal(string: "-88.1")!, code: "USD", locale: usd) == "-$88.10")
        #expect(MoneyFormatter.signed(0, code: "USD", locale: usd) == "$0.00")
    }

    @Test("Coin amounts trim trailing zeros and can carry a symbol")
    func amounts() {
        #expect(MoneyFormatter.amount(Decimal(string: "0.4215")!, symbol: "btc", locale: usd) == "0.4215 BTC")
        #expect(MoneyFormatter.amount(Decimal(string: "12.500")!, locale: usd) == "12.5")
    }

    @Test("Currency code drives the symbol, so a settings change reformats everything")
    func currencySwitch() {
        let value = Decimal(string: "1250.5")!
        #expect(MoneyFormatter.price(value, code: "USD", locale: usd) == "$1,250.50")
        #expect(MoneyFormatter.price(value, code: "GBP", locale: usd) == "£1,250.50")
        #expect(MoneyFormatter.price(value, code: "EUR", locale: usd) == "€1,250.50")
    }
}

@Suite("Percent formatting")
struct PercentFormatterTests {
    private let usd = Locale(identifier: "en_US")

    @Test("Gains are signed, losses keep the minus")
    func signedPercentages() {
        #expect(PercentFormatter.signed(2.41, locale: usd) == "+2.41%")
        #expect(PercentFormatter.signed(-0.87, locale: usd) == "-0.87%")
    }

    @Test("A value that rounds away renders unsigned rather than as -0.00%")
    func negativeZero() {
        #expect(PercentFormatter.signed(-0.001, locale: usd) == "0.00%")
        #expect(PercentFormatter.signed(0, locale: usd) == "0.00%")
    }

    @Test("Plain formatting omits the sign")
    func plainPercentages() {
        #expect(PercentFormatter.plain(12.5, locale: usd) == "12.50%")
        #expect(PercentFormatter.plain(3.14159, fractionDigits: 1, locale: usd) == "3.1%")
    }
}

@Suite("Decimal helpers")
struct DecimalExtensionTests {

    @Test("Rounding matches the precision the formatters render at")
    func rounding() {
        #expect(Decimal(string: "1.005")!.rounded(2) == Decimal(string: "1.01")!)
        #expect(Decimal(string: "-1.005")!.rounded(2) == Decimal(string: "-1.01")!)
        #expect(Decimal(string: "1.004")!.rounded(2) == Decimal(string: "1.00")!)
    }

    @Test("Clamping keeps simulated prices inside a range")
    func clamping() {
        let range: ClosedRange<Decimal> = Decimal(string: "0.0001")!...Decimal(1_000)
        #expect(Decimal(0).clamped(to: range) == Decimal(string: "0.0001")!)
        #expect(Decimal(5_000).clamped(to: range) == Decimal(1_000))
        #expect(Decimal(42).clamped(to: range) == Decimal(42))
    }

    @Test("Double bridge preserves the value within float precision")
    func doubleBridge() {
        #expect(Decimal(string: "67240.5")!.doubleValue == 67_240.5)
    }
}
