//
//  DecimalInput.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Parses a number a **person typed**, as opposed to one that arrived on the wire.
///
/// `CoinMapper` pins `en_US_POSIX` because a payload's format is fixed. User input is the
/// opposite: a German user types `1.234,5` and a British one types `1,234.5`, and both mean
/// the same amount. This reads the current locale's separators and normalises before
/// parsing.
///
/// It is also strict, for the reason `CoinMapper` is: `Decimal(string:)` returns any valid
/// *prefix* rather than `nil`, so `"1.2.3"` would silently become `1.2`. A holding quietly
/// recorded as the wrong size is exactly the bug a portfolio must not have.
enum DecimalInput {

    /// Returns the parsed value, or `nil` if the text is not a complete, well-formed number.
    ///
    /// Blank input returns `nil` rather than zero: an empty field means "not filled in",
    /// which is a different thing from "zero".
    static func parse(_ text: String, locale: Locale = .autoupdatingCurrent) -> Decimal? {
        let decimalSeparator = locale.decimalSeparator ?? "."
        let groupingSeparator = locale.groupingSeparator ?? ","

        var normalised = text.trimmingCharacters(in: .whitespaces)
        guard !normalised.isEmpty else { return nil }

        // Grouping separators are decoration; strip them before anything else. Narrow
        // no-break space is what several locales actually use, and it is invisible.
        normalised = normalised.replacingOccurrences(of: groupingSeparator, with: "")
        normalised = normalised.replacingOccurrences(of: "\u{202F}", with: "")
        normalised = normalised.replacingOccurrences(of: "\u{00A0}", with: "")

        if decimalSeparator != "." {
            normalised = normalised.replacingOccurrences(of: decimalSeparator, with: ".")
        }

        guard isWellFormed(normalised) else { return nil }
        return Decimal(string: normalised, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// An optional sign, ASCII digits, at most one decimal point, and at least one digit.
    private static func isWellFormed(_ string: String) -> Bool {
        var characters = Substring(string)
        if characters.first == "-" || characters.first == "+" {
            characters = characters.dropFirst()
        }

        var hasDigits = false
        var hasPoint = false
        for character in characters {
            if character.isASCII, character.isNumber {
                hasDigits = true
            } else if character == ".", !hasPoint {
                hasPoint = true
            } else {
                return false
            }
        }
        return hasDigits
    }

    /// Renders a value back into a field the same parser can read.
    ///
    /// Without grouping separators: they are for reading, and a field the user is about to
    /// edit should contain exactly what they would type.
    static func text(
        for value: Decimal,
        maxFractionDigits: Int = 8,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(0...maxFractionDigits))
                .grouping(.never)
                .locale(locale)
        )
    }
}
