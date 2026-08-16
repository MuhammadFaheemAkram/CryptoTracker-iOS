//
//  HoldingEditorTests.swift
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

@Suite("Holding editor", .serialized)
@MainActor
struct HoldingEditorViewModelTests {

    private func makeEditor(
        mode: HoldingEditorViewModel.Mode
    ) throws -> (HoldingEditorViewModel, StubMarketRepository, SwiftDataPortfolioRepository, ModelContainer) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        let market = StubMarketRepository()

        let model = HoldingEditorViewModel(
            mode: mode,
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeSettings: ObserveSettingsUseCase(repository: makeTestSettingsStore()),
            addHolding: AddHoldingUseCase(repository: portfolio),
            updateHolding: UpdateHoldingUseCase(repository: portfolio),
            locale: Locale(identifier: "en_US")
        )
        return (model, market, portfolio, container)
    }

    @Test("Adding starts blank, with the coin pre-selected when one was passed")
    func addStartsBlank() throws {
        let (model, _, _, container) = try makeEditor(mode: .add(coinID: "bitcoin"))
        defer { _ = container }

        #expect(model.selectedCoinID == "bitcoin")
        #expect(model.amountText.isEmpty)
        #expect(model.buyPriceText.isEmpty)
        #expect(!model.canSave)
    }

    @Test("Editing pre-fills the fields from the holding")
    func editPreFills() throws {
        let holding = Holding(
            coinID: "bitcoin",
            amount: Decimal(string: "0.5")!,
            buyPrice: Decimal(string: "30000")!
        )
        let (model, _, _, container) = try makeEditor(mode: .edit(holding))
        defer { _ = container }

        #expect(model.selectedCoinID == "bitcoin")
        #expect(model.amountText == "0.5")
        #expect(model.buyPriceText == "30000")
        #expect(model.canSave)
        #expect(model.title == "Edit holding")
    }

    @Test("Save is blocked until there is a coin and a positive amount")
    func saveRequiresCoinAndAmount() throws {
        let (model, _, _, container) = try makeEditor(mode: .add(coinID: nil))
        defer { _ = container }

        #expect(!model.canSave)
        #expect(model.validationMessage == "Choose a coin.")

        model.select("bitcoin")
        #expect(!model.canSave)

        model.amountText = "0"
        #expect(!model.canSave)
        #expect(model.validationMessage == "Amount must be greater than zero.")

        model.amountText = "1.5"
        #expect(model.canSave)
        #expect(model.validationMessage == nil)
    }

    @Test("Nonsense in a field is reported, not silently truncated")
    func malformedAmountIsReported() throws {
        let (model, _, _, container) = try makeEditor(mode: .add(coinID: "bitcoin"))
        defer { _ = container }

        model.amountText = "1.2.3"

        #expect(!model.canSave)
        #expect(model.validationMessage == "Amount doesn't look like a number.")
    }

    @Test("An empty buy price is allowed and saves as zero")
    func emptyBuyPriceIsAirdrop() async throws {
        let (model, market, portfolio, container) = try makeEditor(mode: .add(coinID: "bitcoin"))
        defer { _ = container }
        _ = try await market.loadSeed()

        model.amountText = "10"
        #expect(model.canSave)
        #expect(model.save())

        let holding = try #require(portfolio.current.first)
        #expect(holding.amount == 10)
        #expect(holding.buyPrice == 0)
    }

    @Test("Saving an add writes the holding")
    func saveAddsHolding() async throws {
        let (model, market, portfolio, container) = try makeEditor(mode: .add(coinID: nil))
        defer { _ = container }
        _ = try await market.loadSeed()

        model.select("solana")
        model.amountText = "12.5"
        model.buyPriceText = "100.25"

        #expect(model.save())

        let holding = try #require(portfolio.current.first)
        #expect(holding.coinID == "solana")
        #expect(holding.amount == Decimal(string: "12.5")!)
        #expect(holding.buyPrice == Decimal(string: "100.25")!)
    }

    @Test("Saving an edit replaces the holding rather than adding another")
    func saveEditsHolding() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let portfolio = SwiftDataPortfolioRepository(container: container)
        let market = StubMarketRepository()
        _ = try await market.loadSeed()

        let original = Holding(coinID: "bitcoin", amount: 1, buyPrice: 100)
        try portfolio.add(original)

        let model = HoldingEditorViewModel(
            mode: .edit(original),
            observeCoins: ObserveCoinsUseCase(repository: market),
            observeQuotes: ObserveQuotesUseCase(repository: market),
            observeSettings: ObserveSettingsUseCase(repository: makeTestSettingsStore()),
            addHolding: AddHoldingUseCase(repository: portfolio),
            updateHolding: UpdateHoldingUseCase(repository: portfolio),
            locale: Locale(identifier: "en_US")
        )

        model.amountText = "4"
        #expect(model.save())

        #expect(portfolio.current.count == 1)
        #expect(portfolio.current.first?.amount == 4)
        #expect(portfolio.current.first?.id == original.id)
    }

    @Test("The current price is offered from the live stream")
    func currentPriceComesFromTheStream() async throws {
        let (model, market, _, container) = try makeEditor(mode: .add(coinID: "bitcoin"))
        defer { _ = container }
        _ = try await market.loadSeed()

        #expect(await waitUntil { model.currentPrice != nil })
        #expect(model.currentPrice == Decimal(string: "67240.50")!)

        model.useCurrentPrice()
        #expect(model.buyPriceText == "67240.5")
    }

    @Test("The preview values the amount at the live price")
    func previewShowsWorthNow() async throws {
        let (model, market, _, container) = try makeEditor(mode: .add(coinID: "solana"))
        defer { _ = container }
        _ = try await market.loadSeed()
        #expect(await waitUntil { model.currentPrice != nil })

        model.amountText = "2"

        // 2 × 148.92
        #expect(model.previewValue?.contains("297.84") == true)
    }

    @Test("A save that fails validation reports it instead of closing the sheet")
    func failedSaveKeepsTheSheetOpen() throws {
        let (model, _, portfolio, container) = try makeEditor(mode: .add(coinID: "bitcoin"))
        defer { _ = container }

        model.amountText = "-3"

        #expect(!model.save())
        #expect(model.saveError != nil)
        #expect(portfolio.current.isEmpty)
    }
}
