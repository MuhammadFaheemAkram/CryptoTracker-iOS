//
//  TransactionMapper.swift
//  CryptoTracker
//
//  Phase 7A: ledger entries to and from the API.
//

import Foundation

nonisolated enum TransactionMapper {

    /// The server's transaction → the domain's. Nil for one that can't be read (a currency this app doesn't
    /// offer, a number that doesn't parse): skipped rather than failing the whole pull.
    static func transaction(from dto: TransactionDTO) -> Transaction? {
        guard
            let id = UUID(uuidString: dto.id),
            let currency = Currency.from(code: dto.currency),
            let executedAt = APIDate.parse(dto.executedAt),
            let amount = try? CoinMapper.decimal(dto.amount),
            let price = try? CoinMapper.decimal(dto.price)
        else { return nil }
        return Transaction(
            id: id,
            coinID: dto.coinId,
            type: .from(apiName: dto.type),
            amount: amount,
            price: price,
            fee: dto.fee.flatMap { try? CoinMapper.decimal($0) } ?? 0,
            currency: currency,
            executedAt: executedAt,
            note: dto.note,
            usdRate: dto.usdRate.flatMap { try? CoinMapper.decimal($0) },
            rateDay: dto.rateDate,
            isPending: false
        )
    }

    /// Money as text, never through `Double` (`Ledger.text`: "0.5", "40000").
    static func createBody(_ transaction: Transaction) -> TransactionCreateDTO {
        TransactionCreateDTO(
            id: transaction.id.uuidString.lowercased(),
            coinId: transaction.coinID,
            type: transaction.type.rawValue,
            amount: Ledger.text(transaction.amount),
            price: Ledger.text(transaction.price),
            fee: Ledger.text(transaction.fee),
            currency: transaction.currency.code,
            executedAt: APIDate.format(transaction.executedAt),
            note: transaction.note
        )
    }

    static func updateBody(_ transaction: Transaction) -> TransactionUpdateDTO {
        TransactionUpdateDTO(
            amount: Ledger.text(transaction.amount),
            price: Ledger.text(transaction.price),
            fee: Ledger.text(transaction.fee),
            currency: transaction.currency.code,
            executedAt: APIDate.format(transaction.executedAt),
            note: transaction.note
        )
    }
}
