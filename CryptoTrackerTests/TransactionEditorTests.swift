//
//  TransactionEditorTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Foundation
import SwiftData
import Testing
@testable import CryptoTracker

/// Parsing a number a person typed is a different problem from parsing one that arrived on
/// the wire, and these are the cases that separate them.
@Suite("Decimal input")
struct DecimalInputTests {
    private let en = Locale(identifier: "en_US")
    private let de = Locale(identifier: "de_DE")

    @Test("Plain decimals parse")
    func plainDecimals() {
        #expect(DecimalInput.parse("1.5", locale: en) == Decimal(string: "1.5")!)
        #expect(DecimalInput.parse("0.00000241", locale: en) == Decimal(string: "0.00000241")!)
        #expect(DecimalInput.parse("42", locale: en) == 42)
    }

    @Test("Grouping separators are stripped")
    func groupingSeparators() {
        #expect(DecimalInput.parse("1,234.5", locale: en) == Decimal(string: "1234.5")!)
        #expect(DecimalInput.parse("1.234,5", locale: de) == Decimal(string: "1234.5")!)
    }

    @Test("A comma decimal separator is honoured where that is the convention")
    func commaDecimalSeparator() {
        // The same keystrokes mean different numbers in different places. Pinning POSIX
        // here — as the wire parser does — would read "1,5" as fifteen.
        #expect(DecimalInput.parse("1,5", locale: de) == Decimal(string: "1.5")!)
        #expect(DecimalInput.parse("1.5", locale: en) == Decimal(string: "1.5")!)
    }

    @Test("Surrounding whitespace is ignored")
    func whitespace() {
        #expect(DecimalInput.parse("  2.5  ", locale: en) == Decimal(string: "2.5")!)
    }

    @Test("Empty means not filled in, which is not zero")
    func emptyIsNil() {
        #expect(DecimalInput.parse("", locale: en) == nil)
        #expect(DecimalInput.parse("   ", locale: en) == nil)
    }

    @Test(
        "Malformed input is rejected rather than truncated to a prefix",
        arguments: ["1.2.3", "abc", "1abc", "12 34", "$100", "1,2,3.4.5", "-", "."]
    )
    func malformedIsRejected(text: String) {
        // `Decimal(string:)` would return 1 for "1abc" and 1.2 for "1.2.3". A holding
        // silently recorded as the wrong size is the bug a portfolio must not have.
        #expect(DecimalInput.parse(text, locale: en) == nil)
    }

    @Test("Signs are accepted, so a correction mid-typing is not rejected outright")
    func signs() {
        #expect(DecimalInput.parse("-1.5", locale: en) == Decimal(string: "-1.5")!)
        #expect(DecimalInput.parse("+2", locale: en) == 2)
    }

    @Test("Round-tripping a value through the field preserves it")
    func roundTrip() {
        let value = Decimal(string: "1234.5678")!

        for locale in [en, de] {
            let text = DecimalInput.text(for: value, locale: locale)
            #expect(DecimalInput.parse(text, locale: locale) == value, "failed for \(locale.identifier)")
        }
    }

    @Test("Rendering omits grouping, because the field is for editing not reading")
    func renderingOmitsGrouping() {
        #expect(DecimalInput.text(for: 1_234_567, locale: en) == "1234567")
    }
}

/// Every rule a transaction must pass before it's saved: the server's own, checked first on the phone so the
/// person isn't sent a round trip to learn them.
@Suite("Transaction validator")
struct TransactionValidatorTests {
    private let en = Locale(identifier: "en_US")
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func form(
        coin: String? = "bitcoin", type: TransactionType = .buy, amount: String = "1", price: String = "100",
        fee: String = "", at date: Date? = nil, note: String = ""
    ) -> TransactionForm {
        TransactionForm(coinID: coin, type: type, amount: amount, price: price, fee: fee, executedAt: date ?? now.addingTimeInterval(-60), note: note)
    }

    private func check(_ form: TransactionForm, ledger: [Transaction] = [], editing: UUID? = nil) -> TransactionValidation {
        TransactionValidator.validate(form, touched: true, now: now, ledger: ledger, editingID: editing, locale: en)
    }

    @Test("A complete buy is valid")
    func valid() {
        #expect(check(form()).isValid)
        #expect(check(form()).firstMessage == nil)
    }

    @Test("Blank required fields are named, but only once the person tried to save")
    func blanksAfterTouch() {
        let blank = form(coin: nil, amount: "", price: "")
        let quiet = TransactionValidator.validate(blank, touched: false, now: now, locale: en)
        #expect(!quiet.isValid)
        #expect(quiet.firstMessage == nil)

        let loud = check(blank)
        #expect(loud.coinError == "Choose a coin")
        #expect(loud.amountError == "Enter an amount")
        #expect(loud.priceError == "Enter the price per coin")
    }

    @Test("A sale asks for the price it was sold at")
    func salePriceWording() {
        #expect(check(form(type: .sell, price: "")).priceError == "Enter the price you sold at")
    }

    @Test("Zero or negative amounts, negative prices and fees are refused; a zero price is an airdrop")
    func numbers() {
        #expect(check(form(amount: "0")).amountError == "Amount must be more than zero")
        #expect(check(form(amount: "-1")).amountError == "Amount must be more than zero")
        #expect(check(form(price: "-1")).priceError == "Price cannot be negative")
        #expect(check(form(fee: "-1")).feeError == "A fee cannot be negative")
        #expect(check(form(type: .transferIn, price: "0")).isValid)
        #expect(check(form(amount: "1.2.3")).amountError == "That is not a number")
    }

    @Test("A date more than a minute ahead is refused (a minute of clock drift is fine)")
    func futureDate() {
        #expect(check(form(at: now.addingTimeInterval(30))).isValid)
        #expect(check(form(at: now.addingTimeInterval(120))).dateError == "That date is in the future")
    }

    @Test("A note is at most 500 characters")
    func noteLength() {
        #expect(check(form(note: String(repeating: "a", count: 500))).isValid)
        #expect(check(form(note: String(repeating: "a", count: 501))).noteError == "At most 500 characters")
    }

    @Test("Selling more than was held THEN is refused, naming how much was held")
    func oversell() {
        let ledger = [Transaction.fixture(amount: Decimal(string: "0.5")!, executedAt: now.addingTimeInterval(-3600))]
        let tooMuch = check(form(type: .sell, amount: "1"), ledger: ledger)
        #expect(tooMuch.balanceError == "You held 0.5 then, so you can't sell 1")
        #expect(!tooMuch.isValid)

        // Before the purchase, nothing was held.
        let tooEarly = check(form(type: .sell, amount: "0.5", at: now.addingTimeInterval(-7200)), ledger: ledger)
        #expect(tooEarly.balanceError == "You held 0 then, so you can't sell 0.5")
    }

    @Test("Shrinking a purchase a later sale needs is refused")
    func editBreaksLaterSale() {
        let buy = Transaction.fixture(amount: 2, executedAt: now.addingTimeInterval(-7200))
        let sell = Transaction.fixture(type: .sell, amount: Decimal(string: "1.5")!, executedAt: now.addingTimeInterval(-3600))
        let edit = check(form(amount: "1", at: buy.executedAt), ledger: [buy, sell], editing: buy.id)

        #expect(edit.balanceError == "A later sale would then sell more than you held (only 1)")
    }

    @Test("Deleting a purchase a later sale needs explains why not")
    func deleteProblem() {
        let buy = Transaction.fixture(amount: 1, executedAt: now.addingTimeInterval(-7200))
        let sell = Transaction.fixture(type: .sell, amount: 1, executedAt: now.addingTimeInterval(-3600))

        #expect(TransactionValidator.deleteProblem(buy.id, ledger: [buy, sell])?.hasSuffix("Delete the sale first.") == true)
        #expect(TransactionValidator.deleteProblem(sell.id, ledger: [buy, sell]) == nil)
    }
}

@Suite("Transaction editor", .serialized)
@MainActor
struct TransactionEditorViewModelTests {
    private let en = Locale(identifier: "en_US")
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func makeEditor(
        mode: TransactionEditorViewModel.Mode,
        currency: Currency = .usd,
        fx: FxRepository? = nil,
        ledger: [Transaction] = []
    ) throws -> (TransactionEditorViewModel, StubMarketRepository, SwiftDataPortfolioRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        for transaction in ledger { try portfolio.storeServerCopy(transaction) }
        let market = StubMarketRepository()
        let now = self.now
        let model = TransactionEditorViewModel(
            mode: mode,
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeTransactions: ObserveTransactionsUseCase(repository: portfolio),
            observeCurrency: fx.map { makeCurrencyUseCase(settings: makeTestSettingsStore(currency: currency), fx: $0) }
                ?? makeCurrencyUseCase(settings: makeTestSettingsStore(currency: currency)),
            saveTransaction: SaveTransactionUseCase(repository: portfolio),
            locale: en,
            now: { now }
        )
        return (model, market, portfolio, container)
    }

    @Test("Adding starts blank, in the viewing currency, with the coin and type passed in")
    func addStartsBlank() throws {
        let (model, _, _, container) = try makeEditor(mode: .add(coinID: "solana", type: .sell), currency: .eur)
        defer { _ = container }

        #expect(model.form.coinID == "solana")
        #expect(model.form.type == .sell)
        #expect(model.form.amount.isEmpty)
        #expect(model.form.currency == .eur)
        #expect(model.title.hasPrefix("Add "))
    }

    @Test("Editing pre-fills every field, exactly")
    func editPrefills() throws {
        let existing = Transaction.fixture(
            coinID: "bitcoin", amount: Decimal(string: "0.123456789012345678")!, price: Decimal(string: "45000.5")!,
            fee: 2, currency: .gbp, executedAt: now.addingTimeInterval(-60), note: "dip"
        )
        let (model, _, _, container) = try makeEditor(mode: .edit(existing), ledger: [existing])
        defer { _ = container }

        #expect(model.form.amount == "0.123456789012345678")
        #expect(model.form.price == "45000.5")
        #expect(model.form.fee == "2")
        #expect(model.form.currency == .gbp)
        #expect(model.form.note == "dip")
    }

    @Test("Saving an add writes a pending transaction with the day's rate")
    func saveAdd() throws {
        let (model, _, portfolio, container) = try makeEditor(mode: .add(coinID: "bitcoin", type: .buy), currency: .eur)
        defer { _ = container }
        model.form.amount = "0.5"
        model.form.price = "40000"
        model.form.note = "  first  "

        #expect(model.save())

        let saved = try #require(portfolio.current.first)
        #expect(saved.amount == Decimal(string: "0.5")!)
        #expect(saved.currency == .eur)
        #expect(saved.usdRate == Decimal(string: "0.9")!) // the stub's only EUR day
        #expect(saved.note == "first")
        #expect(saved.isPending)
    }

    @Test("Saving an edit replaces the transaction rather than adding another, keeping the server's rate")
    func saveEdit() throws {
        let existing = Transaction.fixture(currency: .eur, executedAt: now.addingTimeInterval(-60), usdRate: Decimal(string: "0.95")!, rateDay: "2026-12-12")
        let (model, _, portfolio, container) = try makeEditor(mode: .edit(existing), ledger: [existing])
        defer { _ = container }
        model.form.amount = "3"

        #expect(model.save())

        #expect(portfolio.current.count == 1)
        #expect(portfolio.current.first?.amount == 3)
        #expect(portfolio.current.first?.usdRate == Decimal(string: "0.95")!)
    }

    @Test("An oversell is refused and the sheet stays open with the reason")
    func oversellBlocks() throws {
        let (model, _, portfolio, container) = try makeEditor(mode: .add(coinID: "bitcoin", type: .sell))
        defer { _ = container }
        model.form.amount = "1"
        model.form.price = "50000"

        #expect(!model.save())
        #expect(model.saveError == .validation("You held 0 then, so you can't sell 1"))
        #expect(portfolio.current.isEmpty)

        model.form.amount = "0.5" // changing the numbers clears the old reason
        #expect(model.saveError == nil)
    }

    @Test("The current price is offered from the live stream, in the form's currency")
    func currentPrice() async throws {
        let (model, market, _, container) = try makeEditor(mode: .add(coinID: "bitcoin", type: .buy), currency: .eur)
        defer { _ = container }
        _ = try await market.loadSeed()

        #expect(await waitUntil { model.currentPrice != nil })
        #expect(model.currentPrice == Decimal(string: "67240.50")! * Decimal(string: "0.9")!)
        model.useCurrentPrice()
        #expect(DecimalInput.parse(model.form.price, locale: en) == Decimal(string: "60516.45")!)
    }

    @Test("What is held now is shown when selling")
    func heldNow() throws {
        let ledger = [Transaction.fixture(coinID: "bitcoin", amount: 2, executedAt: now.addingTimeInterval(-3600))]
        let (model, _, _, container) = try makeEditor(mode: .add(coinID: "bitcoin", type: .sell), ledger: ledger)
        defer { _ = container }

        #expect(model.heldNow == 2)
    }

    @Test("The editor offers only currencies with a known rate")
    func currencies() throws {
        let (model, _, _, container) = try makeEditor(mode: .add(coinID: nil, type: .buy), fx: StubFxRepository(today: [.eur: Decimal(string: "0.9")!]))
        defer { _ = container }
        // Typing pounds with no pound rate would make a purchase nobody can value.
        #expect(model.currencies == [.usd, .eur])
    }
}
