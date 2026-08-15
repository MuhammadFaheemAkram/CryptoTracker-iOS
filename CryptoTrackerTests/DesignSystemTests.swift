//
//  DesignSystemTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftUI
import Testing
@testable import CryptoTracker

@Suite("Coin glyph palette")
struct CoinGlyphPaletteTests {

    /// Swift's `hashValue` is seeded per process, so a palette built on it would give
    /// Bitcoin a new colour on every launch. This is the regression test for that.
    @Test("Colour assignment is stable for the same identifier")
    func paletteIsDeterministic() {
        let first = CoinGlyphPalette.entry(for: "bitcoin")
        let second = CoinGlyphPalette.entry(for: "bitcoin")
        #expect(first.start == second.start)
        #expect(first.end == second.end)
    }

    @Test("Different identifiers are spread across the palette")
    func paletteSpreads() {
        let ids = ["bitcoin", "ethereum", "solana", "cardano", "ripple", "dogecoin"]
        let starts = Set(ids.map { CoinGlyphPalette.entry(for: $0).start })
        #expect(starts.count > 1)
    }
}

@Suite("Sparkline geometry")
struct SparklineShapeTests {
    private let rect = CGRect(x: 0, y: 0, width: 100, height: 40)

    private func yValues(_ values: [Double]) -> [CGFloat] {
        var ys: [CGFloat] = []
        SparklineShape(values: values, closed: false).path(in: rect).forEach { element in
            switch element {
            case .move(let point), .line(let point):
                ys.append(point.y)
            default:
                break
            }
        }
        return ys
    }

    @Test("A real move spans the full height")
    func risingSeriesUsesFullHeight() {
        let ys = yValues([10, 12, 14])
        #expect(ys.first == rect.maxY)
        #expect(ys.last == rect.minY)
    }

    @Test("Movement below the flat threshold draws as a centred line")
    func negligibleMoveIsFlat() {
        // A stablecoin drifting by 0.004 %: normalising min…max would render this as a
        // mountain range.
        let ys = yValues([2.4100, 2.4101, 2.4099, 2.4100])
        #expect(ys.allSatisfy { $0 == rect.midY })
    }

    @Test("A single point still produces a drawable line")
    func singlePoint() {
        let ys = yValues([42])
        #expect(ys.count == 2)
        #expect(ys.allSatisfy { $0 == rect.midY })
    }

    @Test("An empty series does not crash and stays centred")
    func emptySeries() {
        let ys = yValues([])
        #expect(ys.allSatisfy { $0 == rect.midY })
    }
}

@Suite("Coin row model")
struct CoinRowModelTests {

    @Test("Samples cover every price direction the row can render")
    func samplesCoverDirections() {
        let directions = Set(CoinRowModel.samples.map(\.direction))
        #expect(directions == Set(PriceDirection.allCases))
    }

    @Test("Sample identifiers are unique, so ForEach stays stable")
    func sampleIdentifiersAreUnique() {
        let ids = CoinRowModel.samples.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
