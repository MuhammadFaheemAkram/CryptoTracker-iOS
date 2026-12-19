//
//  TransactionValidator.swift
//  CryptoTracker
//
//  Phase 7A: what was typed → a saveable transaction, or the reason it can't be.
//

import Foundation

/// The transaction editor's fields, as typed.
nonisolated struct TransactionForm: Sendable, Equatable {
    var coinID: String?
    var type: TransactionType = .buy
    var amount = ""
    var price = ""
    var fee = ""
    var currency: Currency = .usd
    var executedAt: Date = .now
    var note = ""
}

/// Each field's problem (nil = fine), and whether the whole form can be saved.
nonisolated struct TransactionValidation: Sendable, Equatable {
    var coinError: String?
    var amountError: String?
    var priceError: String?
    var feeError: String?
    var dateError: String?
    var noteError: String?
    /// The FIFO check: a sale of more than was held at that moment.
    var balanceError: String?
    var isValid = false

    /// The first problem, for a single line under the form.
    var firstMessage: String? {
        [coinError, amountError, priceError, feeError, dateError, noteError, balanceError].compactMap { $0 }.first
    }
}

/// A pure enum, so every rule is testable directly rather than through a view model. The rules are the
/// server's, checked here first so the person hears about a problem while typing rather than from a failed
/// sync later (Android's `TransactionValidator.kt`):
///
/// ```text
/// amount    more than 0 (the type says which way the coins went)
/// price     0 or more (0 = an airdrop or a gift)
/// fee       0 or more, optional
/// date      not in the future
/// note      at most 500 characters
/// balance   a sale can't take more coins than were held at that moment (FIFO, `Ledger`)
/// ```
nonisolated enum TransactionValidator {
    static let maxNoteLength = 500

    /// A small allowance for a phone clock a little behind the server's.
    static let clockSlack: TimeInterval = 60

    /// The candidate's id in the balance check when it's new: sorts after every real id, like Android's "~new".
    static let candidateID = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!

    /// - Parameters:
    ///   - touched: the person tried to save, so blank required fields are now worth complaining about.
    ///   - ledger: every transaction on the phone, for the balance check.
    ///   - editingID: the transaction being edited, which the check REPLACES rather than adds to.
    static func validate(
        _ form: TransactionForm,
        touched: Bool = false,
        now: Date = .now,
        ledger: [Transaction] = [],
        editingID: UUID? = nil,
        locale: Locale = .autoupdatingCurrent
    ) -> TransactionValidation {
        let coinError = (form.coinID ?? "").isEmpty ? "Choose a coin" : nil

        let amount = DecimalInput.parse(form.amount, locale: locale)
        let amountError: String? = if form.amount.trimmingCharacters(in: .whitespaces).isEmpty {
            "Enter an amount"
        } else if amount == nil {
            "That is not a number"
        } else if amount! <= 0 {
            "Amount must be more than zero"
        } else {
            nil
        }

        let price = DecimalInput.parse(form.price, locale: locale)
        let priceError: String? = if form.price.trimmingCharacters(in: .whitespaces).isEmpty {
            form.type == .sell ? "Enter the price you sold at" : "Enter the price per coin"
        } else if price == nil {
            "That is not a number"
        } else if price! < 0 {
            "Price cannot be negative"
        } else {
            nil
        }

        let fee: Decimal? = form.fee.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : DecimalInput.parse(form.fee, locale: locale)
        let feeError: String? = if fee == nil {
            "That is not a number"
        } else if fee! < 0 {
            "A fee cannot be negative"
        } else {
            nil
        }

        let dateError = form.executedAt > now.addingTimeInterval(clockSlack) ? "That date is in the future" : nil
        let noteError = form.note.count > maxNoteLength ? "At most \(maxNoteLength) characters" : nil

        let fieldsValid = [coinError, amountError, priceError, feeError, dateError, noteError].allSatisfy { $0 == nil }
        var balanceError: String?
        if fieldsValid, let amount, let price, let fee, let coinID = form.coinID {
            let candidate = Transaction(
                id: editingID ?? candidateID,
                coinID: coinID,
                type: form.type,
                amount: amount,
                price: price,
                fee: fee,
                currency: form.currency,
                executedAt: form.executedAt
            )
            balanceError = balanceProblem(candidate, ledger: ledger)
        }

        return TransactionValidation(
            coinError: touched ? coinError : nil,
            amountError: touched ? amountError : nil,
            priceError: touched ? priceError : nil,
            feeError: touched ? feeError : nil,
            dateError: dateError,
            noteError: noteError,
            // Shown as soon as it's true, touched or not: it's about the numbers, not a forgotten field.
            balanceError: balanceError,
            isValid: fieldsValid && balanceError == nil
        )
    }

    /// Would the ledger, with this transaction in it, ever sell more than was held? Checked for buys and edits
    /// too: making an old purchase smaller can leave a later sale short.
    static func balanceProblem(_ candidate: Transaction, ledger: [Transaction]) -> String? {
        guard let oversold = PortfolioCalculator.oversold(existing: ledger, candidate: candidate) else { return nil }
        let held = Ledger.text(oversold.held)
        if oversold.entryID == candidate.id.uuidString.lowercased() {
            return "You held \(held) then, so you can't sell \(Ledger.text(oversold.selling))"
        }
        return "A later sale would then sell more than you held (only \(held))"
    }

    /// The message for deleting `id`, if that would leave a later sale short.
    static func deleteProblem(_ id: UUID, ledger: [Transaction]) -> String? {
        guard let oversold = PortfolioCalculator.oversoldWithout(existing: ledger, removing: id) else { return nil }
        return "A later sale needs these coins (you'd hold only \(Ledger.text(oversold.held)) then). Delete the sale first."
    }
}
