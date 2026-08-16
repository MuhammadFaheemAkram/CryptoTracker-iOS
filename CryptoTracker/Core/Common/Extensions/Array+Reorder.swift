//
//  Array+Reorder.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

extension Array {

    /// Applies a drag-to-reorder and returns the result.
    ///
    /// SwiftUI ships `move(fromOffsets:toOffset:)` with exactly these semantics, but it
    /// lives in SwiftUI — and the repository that needs it is in the data layer, which has
    /// no business importing a UI framework. Reimplementing it here keeps that boundary
    /// intact and, as a bonus, makes the logic directly testable.
    ///
    /// `destination` is an index into the **original** array, which is what `onMove` hands
    /// over: moving item 0 to offset 2 of `[A, B, C, D]` yields `[B, A, C, D]`, not
    /// `[B, C, A, D]`.
    func reordered(fromOffsets offsets: IndexSet, toOffset destination: Int) -> [Element] {
        let sources = offsets.sorted().filter { indices.contains($0) }
        guard !sources.isEmpty else { return self }

        let moved = sources.map { self[$0] }

        var remaining = self
        for index in sources.reversed() {
            remaining.remove(at: index)
        }

        // Every removed element that sat before the destination shifts it left by one.
        let shift = sources.filter { $0 < destination }.count
        let insertion = Swift.min(Swift.max(destination - shift, 0), remaining.count)

        remaining.insert(contentsOf: moved, at: insertion)
        return remaining
    }
}
