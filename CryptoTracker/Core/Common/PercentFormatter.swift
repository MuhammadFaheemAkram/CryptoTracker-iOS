//
//  PercentFormatter.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Formats 24h change and P/L percentages.
///
/// Input is already expressed in percent (`2.34` means 2.34 %), matching how market APIs
/// report `price_change_percentage_24h`.
enum PercentFormatter {

    /// `+2.34%` / `-0.87%` / `0.00%`.
    ///
    /// Values that round away to nothing render unsigned, so a stationary price never
    /// shows a misleading `-0.00%`.
    static func signed(
        _ value: Double,
        fractionDigits: Int = 2,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let rounded = round(value, to: fractionDigits)
        let text = plain(abs(rounded), fractionDigits: fractionDigits, locale: locale)
        if rounded > 0 { return "+" + text }
        if rounded < 0 { return "-" + text }
        return text
    }

    /// `2.34%` with no sign.
    static func plain(
        _ value: Double,
        fractionDigits: Int = 2,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let number = value.formatted(
            .number.precision(.fractionLength(fractionDigits)).locale(locale)
        )
        return number + "%"
    }

    /// Rounds to the precision that will actually be displayed, so sign decisions are
    /// made on the rendered value rather than the raw one.
    private static func round(_ value: Double, to fractionDigits: Int) -> Double {
        guard value.isFinite else { return 0 }
        let scale = pow(10.0, Double(fractionDigits))
        return (value * scale).rounded() / scale
    }
}
