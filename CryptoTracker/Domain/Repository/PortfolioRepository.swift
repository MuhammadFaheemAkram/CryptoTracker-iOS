//
//  PortfolioRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// The portfolio's ledger (Phase 7A; holdings before that).
///
/// What the screens see: every transaction except the ones deleted here and not yet confirmed. Writes return
/// at once (offline too) and mark the row pending; `SyncEngine` sends it when someone is signed in.
@MainActor
protocol PortfolioRepository: AnyObject {
    /// Emits the current ledger immediately on subscribe, then on every change. Newest first.
    var transactions: AnyPublisher<[Transaction], Never> { get }

    var current: [Transaction] { get }

    /// Adds a new transaction, or replaces the one with the same id (an edit).
    func save(_ transaction: Transaction) throws

    /// Removes a transaction. Unknown ids are ignored: deleting twice is not an error.
    func delete(id: UUID) throws
}
