//
//  Decimal+Extensions.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

extension Decimal {

    /// Lossy bridge to `Double`, for the places that genuinely need one: chart plotting,
    /// percentage maths and the random walk in the price ticker.
    ///
    /// Money itself stays `Decimal` everywhere else — binary floating point cannot hold
    /// `0.1`, and a portfolio total that drifts by cents is a bug users notice.
    var doubleValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }

    /// Rounds to `scale` decimal places using bankers-free "plain" rounding, the same
    /// rule the currency formatters apply when they render.
    func rounded(_ scale: Int, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, scale, mode)
        return result
    }

    /// Clamps into a closed range — used to keep simulated prices above zero.
    func clamped(to range: ClosedRange<Decimal>) -> Decimal {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
