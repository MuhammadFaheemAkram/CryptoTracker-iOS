//
//  PriceDirectionTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import Testing
@testable import CryptoTracker

/// `PriceDirection` is the piece the Phase 3 `scan` operator will emit for every tick, so
/// its comparison rules are worth pinning down before anything streams into them.
@Suite("Price direction")
struct PriceDirectionTests {

    @Test(
        "Direction follows the move between two prices",
        arguments: [
            (Decimal(100), Decimal(101), PriceDirection.up),
            (Decimal(100), Decimal(99), PriceDirection.down),
            (Decimal(100), Decimal(100), PriceDirection.flat)
        ]
    )
    func directionFromPrices(previous: Decimal, current: Decimal, expected: PriceDirection) {
        #expect(PriceDirection(previous: previous, current: current) == expected)
    }

    @Test("A change smaller than a cent still counts as a move")
    func tinyMoveIsNotFlat() {
        let previous = Decimal(string: "0.00002410")!
        let current = Decimal(string: "0.00002411")!
        #expect(PriceDirection(previous: previous, current: current) == .up)
    }

    @Test("Percent-derived direction treats exactly zero as flat")
    func directionFromPercent() {
        #expect(PriceDirection.from(percentChange: 0.01) == .up)
        #expect(PriceDirection.from(percentChange: -0.01) == .down)
        #expect(PriceDirection.from(percentChange: 0) == .flat)
    }

    @Test("A change that rounds away to 0.00 % is flat, so no arrow contradicts the number")
    func roundedAwayChangeIsFlat() {
        // `PriceChangeBadge` derives its arrow from the rendered value. Without rounding
        // first, USDC at -0.0004 % showed a red down arrow beside "0.00%".
        #expect(PriceDirection.from(percentChange: PercentFormatter.rounded(-0.0004)) == .flat)
        #expect(PriceDirection.from(percentChange: PercentFormatter.rounded(0.0004)) == .flat)
        #expect(PriceDirection.from(percentChange: PercentFormatter.rounded(-0.02)) == .down)
    }

    @Test("Glyph and spoken description exist for every case")
    func presentationIsExhaustive() {
        for direction in PriceDirection.allCases {
            #expect(!direction.symbolName.isEmpty)
            #expect(!direction.accessibilityWord.isEmpty)
        }
    }
}
