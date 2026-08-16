//
//  PortfolioRepository.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// The user's holdings.
///
/// Same shape as `WatchlistRepository`, for the same reasons: reads are a stream because
/// two screens show holdings and both must agree the instant one changes; writes are
/// synchronous and `throws` because a local store either accepts a change or it does not.
@MainActor
protocol PortfolioRepository: Sendable {

    /// Emits the current holdings immediately on subscribe, then on every change.
    var holdings: AnyPublisher<[Holding], Never> { get }

    var current: [Holding] { get }

    func add(_ holding: Holding) throws

    /// Replaces an existing holding, matched by id. Unknown ids are ignored rather than
    /// inserted — an edit for something that has been deleted should not resurrect it.
    func update(_ holding: Holding) throws

    func remove(id: UUID) throws
}
