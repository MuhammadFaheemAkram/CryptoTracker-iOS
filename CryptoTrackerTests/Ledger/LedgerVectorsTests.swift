//
//  LedgerVectorsTests.swift
//  CryptoTrackerTests
//
//  Phase 7A: the phone's FIFO against the server's, case by case.
//

import Foundation
import Testing
@testable import CryptoTracker

/// Finds the test bundle (the tests run inside the app, so `Bundle.main` is the APP's bundle).
private final class TestBundleToken {}

/// Reads a JSON file copied into the test target's `Resources` folder.
nonisolated func testResource(_ name: String) throws -> Data {
    let bundle = Bundle(for: TestBundleToken.self)
    let url = try #require(
        bundle.url(forResource: name, withExtension: "json")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "contract"),
        "\(name).json is missing from the test bundle"
    )
    return try Data(contentsOf: url)
}

/// `ledger_vectors.json` was written by the API's `scripts/export_ledger_vectors.py`, which ran the REAL
/// `app/domain/ledger.py` over 312 ledgers: one hand-written case per rule (the docstring example, fees, a full
/// exit with no dust, same-instant ordering, an airdrop, oversells, currencies, 38-digit amounts) and 300
/// random ones. It is the same file Android checks itself against.
///
/// For each case this test:
///  1. makes each transaction's factor with the phone's `ExchangeRates.factor` (so the currency rule is
///     checked too, not given),
///  2. replays them with the phone's `Ledger`,
///  3. demands the server's digits: amount, cost basis, realised profit and average cost, rounded to the 18
///     places the API carries; or the same `Oversold` (which sale, how much was held).
///
/// Think of it as an exam the server sat first: the phone has to give the same answers, not merely similar
/// ones.
///
/// **One known, pinned difference.** Swift's `Decimal` keeps 38 significant digits; the server's Python
/// `Decimal` (and Android's `BigDecimal`) keep 80. When a ledger's money runs into the billions WITH 18
/// decimals, a product like `cost × remaining` needs more than 38 digits and the phone rounds it a step
/// earlier, so the 18th decimal can end one unit off. That happens in exactly 3 of the 312 cases (random 15,
/// 95 and 145). The test allows precisely that (one unit in the 18th place, only on numbers of 27 or more digits, only
/// in those cases) and fails on anything else. Nobody sees it: screens show 2 decimals.
@Suite("Ledger vectors (the server's FIFO)")
struct LedgerVectorsTests {

    // MARK: - The file's shape

    private struct Document: Decodable {
        let precision: Int
        let rounding: String
        let cases: [Case]
    }

    private struct Case: Decodable {
        let name: String
        let reportCurrency: String
        let transactions: [Row]
        let positions: [String: Expected]?
        let oversold: ExpectedOversold?
    }

    private struct Row: Decodable {
        let id: String
        let coinId: String
        let type: String
        let amount: String
        let price: String
        let fee: String
        let executedAt: String
        let currency: String
        let usdRate: String
        let reportRate: String?
    }

    private struct Expected: Decodable {
        let amount: String
        let costBasis: String
        let realizedPnl: String
        let averageCost: String?
        let transactions: Int
    }

    private struct ExpectedOversold: Decodable {
        let coinId: String
        let transactionId: String
        let held: String
        let selling: String
    }

    private func document() throws -> Document {
        try JSONDecoder().decode(Document.self, from: testResource("ledger_vectors"))
    }

    // MARK: - Tests

    @Test("The vectors use the rounding the phone uses, and there are enough of them")
    func sameRounding() throws {
        let document = try document()
        // HALF_EVEN is the server's; `DecimalMath` rounds `.bankers`, which is the same rule.
        #expect(document.rounding == "HALF_EVEN")
        #expect(document.cases.count >= 300)
    }

    @Test("Every ledger gives the server's positions to the last digit")
    func everyCaseMatches() throws {
        let document = try document()
        var checked = 0
        var lastDigitCases: Set<String> = []

        /// Exactly the server's digits, or, for a number too long for 38 digits, one unit in the 18th place.
        func matches(_ got: Decimal, _ want: String, case name: String) -> Bool {
            let text = Ledger.text(Ledger.money(got))
            if text == want { return true }
            let significant = want.filter(\.isNumber).drop { $0 == "0" }.count
            let difference = abs(DecimalMath.subtract(Ledger.money(got), Decimal(string: want)!))
            if significant >= 27, difference == Decimal(string: "0.000000000000000001")! {
                lastDigitCases.insert(name)
                return true
            }
            return false
        }

        for item in document.cases {
            let entries = try entries(of: item)

            if let expected = item.oversold {
                do {
                    _ = try Ledger.replay(entries)
                    Issue.record("\(item.name): should be oversold")
                } catch let error as Ledger.Oversold {
                    #expect(error.coinID == expected.coinId, "\(item.name): coin")
                    #expect(error.entryID == expected.transactionId, "\(item.name): sale")
                    #expect(Ledger.text(error.held) == expected.held, "\(item.name): held")
                    #expect(Ledger.text(error.selling) == expected.selling, "\(item.name): selling")
                }
            } else {
                let positions = Dictionary(uniqueKeysWithValues: try Ledger.replay(entries).map { ($0.coinID, $0) })
                let expected = try #require(item.positions, "\(item.name): no positions")
                #expect(Set(positions.keys) == Set(expected.keys), "\(item.name): coins")

                for (coinID, want) in expected {
                    guard let got = positions[coinID] else { continue }
                    let label = "\(item.name)/\(coinID)"
                    #expect(Ledger.text(got.amount) == want.amount, "\(label): amount")
                    #expect(matches(got.costBasis, want.costBasis, case: item.name), "\(label): cost basis \(Ledger.text(Ledger.money(got.costBasis))) ≠ \(want.costBasis)")
                    #expect(matches(got.realized, want.realizedPnl, case: item.name), "\(label): realised \(Ledger.text(Ledger.money(got.realized))) ≠ \(want.realizedPnl)")
                    #expect(got.averageCost.map { Ledger.text(Ledger.money($0)) } == want.averageCost, "\(label): average cost")
                    #expect(got.transactions == want.transactions, "\(label): transactions")
                }
            }
            checked += 1
        }

        #expect(checked == document.cases.count)
        // Not "at most 3": exactly these. A new near-miss, or one of these becoming exact, is worth a look.
        #expect(lastDigitCases == ["random 15", "random 95", "random 145"])
    }

    /// The case's transactions as ledger entries, each factor made by `ExchangeRates.factor` from the
    /// transaction's currency, its `usdRate`, and the report currency's rate on that day.
    private func entries(of item: Case) throws -> [Ledger.Entry] {
        let reportCurrency = try #require(Currency.from(code: item.reportCurrency), "\(item.name): report currency")
        let day = "2026-01-01"

        return try item.transactions.map { row in
            let currency = try #require(Currency.from(code: row.currency), "\(item.name): \(row.currency)")
            let rates = ExchangeRates(
                byDay: row.reportRate.map { [day: [reportCurrency: Decimal(string: $0)!]] } ?? [:],
                latestDay: day
            )
            let factor = try #require(
                rates.factor(from: currency, usdRate: Decimal(string: row.usdRate)!, day: day, to: reportCurrency),
                "\(item.name): no factor for \(row.id)"
            )
            return Ledger.Entry(
                id: row.id,
                coinID: row.coinId,
                type: try #require(TransactionType(rawValue: row.type)),
                amount: Decimal(string: row.amount)!,
                price: Decimal(string: row.price)!,
                fee: Decimal(string: row.fee)!,
                executedAt: try #require(APIDate.parse(row.executedAt), "\(item.name): date"),
                factor: factor
            )
        }
    }
}
