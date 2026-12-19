//
//  SheetRoute.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation

/// Every modal sheet the app presents, presented from the root (so any tab can ask for one).
enum SheetRoute: Identifiable, Hashable, Sendable {
    /// Phase 7A: record a buy, sale or transfer. A coin id pre-selects it — the path in from Coin Detail and
    /// from a coin's history.
    case addTransaction(coinID: String?, type: TransactionType)
    /// Phase 7A: edit an existing transaction.
    case editTransaction(id: UUID)
    /// Phase 7A: sign in or create an account.
    case signIn
    /// Phase 7B: a new price alert, for this coin if one is given (from Coin Detail).
    case newAlert(coinID: String?)

    var id: String {
        switch self {
        case .addTransaction(let coinID, let type): "add-\(coinID ?? "any")-\(type.rawValue)"
        case .editTransaction(let id): "edit-\(id.uuidString)"
        case .signIn: "sign-in"
        case .newAlert(let coinID): "new-alert-\(coinID ?? "any")"
        }
    }
}
