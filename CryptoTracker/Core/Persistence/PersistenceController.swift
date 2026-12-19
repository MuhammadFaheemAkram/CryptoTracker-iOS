//
//  PersistenceController.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftData

/// Builds the app's `ModelContainer`.
///
/// One schema, declared in one place, so adding a model in a later phase is a single-line
/// change here rather than a hunt through the app for every container that needs updating.
enum PersistenceController {

    /// Every `@Model` the app stores.
    static var schema: Schema {
        // Phase 7A adds two models and two properties with default values: changes SwiftData migrates by
        // itself (a "lightweight" migration), so no VersionedSchema is needed. HoldingRecord stays in the
        // schema only so the store can still be opened and read once; `LegacyHoldingsMigration` turns every
        // holding into a BUY transaction and empties it.
        Schema([WatchItem.self, HoldingRecord.self, TransactionRecord.self, FxRateRecord.self])
    }

    /// - Parameter inMemory: `true` gives a store that never touches disk. Every SwiftData
    ///   test builds its own, so no test can see another's data and none of them leave
    ///   anything behind.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    /// The container the app launches with.
    ///
    /// A store that cannot be opened is almost always a schema change without a migration —
    /// a programmer error, not a user one. In debug that trips an assertion so it is caught
    /// immediately; in release the app falls back to an in-memory store, which loses the
    /// watchlist but keeps the app usable rather than crashing on launch.
    static func makeAppContainer() -> ModelContainer {
        do {
            return try makeContainer()
        } catch {
            assertionFailure("Could not open the on-disk store: \(error)")
            return (try? makeContainer(inMemory: true)) ?? {
                // An in-memory container failing means the schema itself is invalid, which
                // no runtime fallback can rescue.
                fatalError("Could not build a model container for the app's schema: \(error)")
            }()
        }
    }
}
