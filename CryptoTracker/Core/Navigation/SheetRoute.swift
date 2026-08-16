//
//  SheetRoute.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Every modal the app can present, as data.
///
/// Separate from `Route` because a sheet is not a push: it has no stack, no back button and
/// no per-tab history. Modelling both as one enum would mean every destination switch had
/// to handle cases that can never reach it.
///
/// `Identifiable` so SwiftUI's `sheet(item:)` can drive presentation from an optional —
/// which makes "which sheet is showing" a single value rather than a set of booleans that
/// can all be true at once.
enum SheetRoute: Identifiable, Hashable, Sendable {
    /// Add a holding. A coin id pre-selects it — the path in from Coin Detail.
    case addHolding(coinID: String?)
    /// Edit an existing holding.
    case editHolding(id: UUID)

    var id: String {
        switch self {
        case .addHolding(let coinID): "add-\(coinID ?? "any")"
        case .editHolding(let id): "edit-\(id.uuidString)"
        }
    }
}
