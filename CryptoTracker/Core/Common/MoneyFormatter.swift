//
//  MoneyFormatter.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Currency formatting for a market where prices span nine orders of magnitude.
///
/// Built on `FormatStyle` rather than a cached `NumberFormatter`: the format styles are
/// value types, so there is no shared mutable formatter to guard in Swift 6, and each
/// call stays locale-correct. `locale` is injectable so tests are deterministic.
enum MoneyFormatter {

    /// Fraction digits chosen from the magnitude of the price.
    ///
    /// $67,000 wants two decimals; SHIB at $0.0000241 needs six or the row reads "$0.00".
    ///
    /// The first comparison is made on the *rounded* value so the threshold does not fall
    /// between two prices that display identically: USDT at 1.0002 and USDC at 0.9999 both
    /// render as $1.00, and showing one of them as `$1.0000` makes two stablecoins side by
    /// side look like different kinds of thing.
    static func fractionDigits(for value: Decimal) -> Int {
        let magnitude = abs(value)
        if magnitude == 0 { return 2 }
        if magnitude.rounded(2) >= 1 { return 2 }
        if magnitude >= Decimal(string: "0.01")! { return 4 }
        return 6
    }

    /// A coin price, e.g. `$67,240.50` or `$0.000024`.
    static func price(
        _ value: Decimal,
        code: String,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        value.formatted(
            .currency(code: code)
                .precision(.fractionLength(fractionDigits(for: value)))
                .locale(locale)
        )
    }

    /// A large figure shortened for a stat tile, e.g. `$1.32T`, `$845.10B`.
    ///
    /// Market caps and 24h volumes are unreadable in full, and truncating them in the
    /// view would scatter this rule across screens.
    static func compact(
        _ value: Decimal,
        code: String,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let magnitude = abs(value)
        let units: [(threshold: Decimal, suffix: String)] = [
            (Decimal(1_000_000_000_000), "T"),
            (Decimal(1_000_000_000), "B"),
            (Decimal(1_000_000), "M"),
            (Decimal(1_000), "K")
        ]

        for unit in units where magnitude >= unit.threshold {
            let scaled = value / unit.threshold
            let text = scaled.formatted(
                .currency(code: code).precision(.fractionLength(2)).locale(locale)
            )
            return text + unit.suffix
        }

        return value.formatted(
            .currency(code: code).precision(.fractionLength(2)).locale(locale)
        )
    }

    /// A profit or loss with an explicit sign, e.g. `+$1,204.30` / `-$88.10`.
    ///
    /// The sign is applied to the magnitude rather than left to the format style so that
    /// gains read `+$…` — the default style only ever marks negatives.
    static func signed(
        _ value: Decimal,
        code: String,
        fractionDigits: Int = 2,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let rounded = value.rounded(fractionDigits)
        let text = abs(rounded).formatted(
            .currency(code: code).precision(.fractionLength(fractionDigits)).locale(locale)
        )
        if rounded > 0 { return "+" + text }
        if rounded < 0 { return "-" + text }
        return text
    }

    /// A quantity of coin, e.g. `0.4215 BTC`. Trailing zeros are trimmed.
    static func amount(
        _ value: Decimal,
        symbol: String? = nil,
        maxFractionDigits: Int = 8,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let text = value.formatted(
            .number.precision(.fractionLength(0...maxFractionDigits)).locale(locale)
        )
        guard let symbol else { return text }
        return "\(text) \(symbol.uppercased())"
    }
}
