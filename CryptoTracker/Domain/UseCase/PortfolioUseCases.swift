//
//  PortfolioUseCases.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

// Phase 7A: the portfolio is a ledger. Holdings became transactions (buy, sell, transfer in), and these use
// cases are where the ledger's rules are enforced for EVERY caller, the editor and any future import alike.

@MainActor
struct ObserveTransactionsUseCase {
    private let repository: PortfolioRepository

    init(repository: PortfolioRepository) {
        self.repository = repository
    }

    /// Newest first.
    func execute() -> AnyPublisher<[Transaction], Never> {
        repository.transactions
    }

    /// Direct read, for the editor sheet opening on an existing transaction.
    func transaction(id: UUID) -> Transaction? {
        repository.current.first { $0.id == id }
    }

    var current: [Transaction] { repository.current }
}

@MainActor
struct SaveTransactionUseCase {
    private let repository: PortfolioRepository

    init(repository: PortfolioRepository) {
        self.repository = repository
    }

    /// Adds a new transaction or replaces the one with the same id.
    func execute(_ transaction: Transaction) throws {
        guard transaction.amount > 0 else { throw AppError.validation("Amount must be more than zero.") }
        guard transaction.price >= 0 else { throw AppError.validation("Price cannot be negative.") }
        guard transaction.fee >= 0 else { throw AppError.validation("A fee cannot be negative.") }
        // The FIFO rule, the server's: never below zero, at any moment.
        if let problem = TransactionValidator.balanceProblem(transaction, ledger: repository.current) {
            throw AppError.validation(problem + ".")
        }
        try repository.save(transaction)
    }
}

@MainActor
struct DeleteTransactionUseCase {
    private let repository: PortfolioRepository

    init(repository: PortfolioRepository) {
        self.repository = repository
    }

    func execute(id: UUID) throws {
        // Deleting a purchase that a later sale needed would leave that sale short: refused here, as the
        // server would refuse it.
        if let problem = TransactionValidator.deleteProblem(id, ledger: repository.current) {
            throw AppError.validation(problem)
        }
        try repository.delete(id: id)
    }
}
