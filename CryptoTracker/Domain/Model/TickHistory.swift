//
//  TickHistory.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// One price at one moment, as the chart plots it.
struct PricePoint: Identifiable, Sendable, Equatable {
    let date: Date
    let price: Decimal

    var id: Date { date }
}

/// A bounded window of recent prices.
///
/// Bounded matters: a session left open for an hour at one tick per second would otherwise
/// accumulate 3,600 points, all of them re-plotted on every tick, for a chart 350 points
/// wide. Sixty points is more than the chart can distinguish and costs nothing to carry.
///
/// A value type with a pure `appending(_:)` rather than a mutating class, so the whole
/// thing can be threaded through a Combine `scan` — and tested without one.
struct TickHistory: Sendable, Equatable {
    private(set) var points: [PricePoint]
    let capacity: Int

    init(capacity: Int = 60, points: [PricePoint] = []) {
        self.capacity = Swift.max(1, capacity)
        self.points = Array(points.suffix(self.capacity))
    }

    /// Returns a new history with `point` appended, dropping the oldest if full.
    ///
    /// `removeFirst` on an array is O(n), which would matter for a large buffer and does
    /// not for sixty elements — a ring buffer here would be more code for no measurable
    /// gain.
    func appending(_ point: PricePoint) -> TickHistory {
        // Ignore a repeat of the same instant: the ticker stamps every coin in a snapshot
        // with one `Date`, so a screen that resubscribes must not record it twice.
        if let last = points.last, last.date == point.date {
            return self
        }

        var next = points
        next.append(point)
        if next.count > capacity {
            next.removeFirst(next.count - capacity)
        }
        return TickHistory(capacity: capacity, points: next)
    }

    var isEmpty: Bool { points.isEmpty }
    var count: Int { points.count }
    var latest: PricePoint? { points.last }

    /// True once there is enough to draw a line rather than a dot.
    var isPlottable: Bool { points.count >= 2 }
}
