//
//  PortfolioUseCases.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// Streams the user's holdings.
@MainActor
struct ObserveHoldingsUseCase {
    private let repository: PortfolioRepository

    init(repository: PortfolioRepository) {
        self.repository = repository
    }

    func execute() -> AnyPublisher<[Holding], Never> {
        repository.holdings
    }

    /// Direct read, for the editor sheet opening on an existing holding.
    func holding(id: UUID) -> Holding? {
        repository.current.first { $0.id == id }
    }
}

/// Records a purchase.
@MainActor
struct AddHoldingUseCase {
    private let repository: PortfolioRepository

    init(repository: PortfolioRepository) {
        self.repository = repository
    }

    func execute(_ holding: Holding) throws {
        // A zero or negative amount is not a holding. Rejecting it here rather than in the
        // form means every caller gets the rule, including a future import or deep link.
        guard holding.amount > 0 else { throw AppError.validation("Amount must be greater than zero.") }
        guard holding.buyPrice >= 0 else { throw AppError.validation("Buy price cannot be negative.") }
        try repository.add(holding)
    }
}

/// Edits an existing holding.
@MainActor
struct UpdateHoldingUseCase {
    private let repository: PortfolioRepository

    init(repository: PortfolioRepository) {
        self.repository = repository
    }

    func execute(_ holding: Holding) throws {
        guard holding.amount > 0 else { throw AppError.validation("Amount must be greater than zero.") }
        guard holding.buyPrice >= 0 else { throw AppError.validation("Buy price cannot be negative.") }
        try repository.update(holding)
    }
}

/// Deletes a holding.
@MainActor
struct RemoveHoldingUseCase {
    private let repository: PortfolioRepository

    init(repository: PortfolioRepository) {
        self.repository = repository
    }

    func execute(id: UUID) throws {
        try repository.remove(id: id)
    }
}
