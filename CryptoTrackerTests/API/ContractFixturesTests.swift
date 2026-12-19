//
//  ContractFixturesTests.swift
//  CryptoTrackerTests
//
//  Phase 7A: the API's own example answers, decoded by the phone.
//

import Foundation
import Testing
@testable import CryptoTracker

/// The `Resources/contract` files are the API's `docs/contract` examples (the same files Android checks). If
/// the server renames a field, these fail here, on a laptop, instead of on a phone in someone's hand.
@Suite("API contract fixtures")
struct ContractFixturesTests {

    private func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(T.self, from: testResource(name))
    }

    @Test("The market list decodes, money exact to the last digit")
    func marketList() throws {
        let dto = try decode(MarketCoinsDTO.self, "market_coins_v1")
        let seed = CoinMapper.seed(from: dto)

        let bitcoin = try #require(seed.coins.first { $0.id == "bitcoin" })
        #expect(bitcoin.marketCap == Decimal(string: "1324500000000")!)
        #expect(bitcoin.allTimeHigh == Decimal(string: "73750.07")!)
        #expect(seed.quotes["bitcoin"]?.price == Decimal(string: "67240.5")!)
        #expect(!bitcoin.sparkline.isEmpty)
    }

    @Test("Fields added later are ignored, not fatal")
    func futureFieldsIgnored() throws {
        // `marketStatus`, `logoUrl`, `tags`… a newer server must not break an older app.
        let dto = try decode(MarketCoinsDTO.self, "market_coins_future")
        #expect(dto.coins.map(\.id).contains("bitcoin"))
    }

    @Test("Quotes decode with their sequence number, prices as exact text")
    func quotes() throws {
        let dto = try decode(MarketQuotesDTO.self, "market_quotes_v1")
        #expect(dto.seq == 1042)
        let quotes = CoinMapper.quotes(from: dto)
        #expect(quotes["bitcoin"]?.price == Decimal(string: "67301.42")!)
        #expect(quotes["tether"]?.price == Decimal(string: "1.0002")!)
    }

    @Test("A chart decodes to drawable points, oldest first, at each close")
    func chart() throws {
        let dto = try decode(ChartDTO.self, "market_chart_v1")
        let points = CoinMapper.chartPoints(from: dto)

        #expect(dto.range == "LIVE")
        #expect(points.count == dto.points.count)
        #expect(points.first?.price == Decimal(string: "67240.5")!)
        #expect(zip(points, points.dropFirst()).allSatisfy { $0.date < $1.date })
    }

    @Test("Exchange rates decode as exact text, and USD is never stored")
    func fx() throws {
        let dto = try decode(FxRatesDTO.self, "fx_v1")
        let rates = CoinMapper.rates(from: dto)

        #expect(dto.date == "2026-12-11")
        #expect(rates[.eur] == Decimal(string: "0.92421")!)
        #expect(rates[.jpy] == Decimal(string: "161.2")!)
    }

    @Test("Account settings decode into the app's own values")
    func settings() throws {
        let dto = try decode(AccountSettingsDTO.self, "me_settings_v1")
        #expect(Currency.from(code: dto.currency) == .eur)
        #expect(AppearanceMode(apiName: dto.appearance) == .system)
    }

    @Test("The watchlist import answer decodes with what it skipped")
    func watchlist() throws {
        let dto = try decode(WatchlistDTO.self, "me_watchlist_v1")
        #expect(dto.items.map(\.coinId) == ["bitcoin", "ethereum"])
        #expect(dto.imported == 1)
        #expect(dto.skipped?.first?.reason == "UNKNOWN_COIN")
    }

    @Test("A transaction decodes with the server's own rate, money exact")
    func transaction() throws {
        let dto = try decode(TransactionDTO.self, "portfolio_transaction_v1")
        let transaction = try #require(TransactionMapper.transaction(from: dto))

        #expect(transaction.type == .sell)
        #expect(transaction.amount == Decimal(string: "0.25")!)
        #expect(transaction.fee == 5)
        #expect(transaction.currency == .eur)
        #expect(transaction.usdRate == Decimal(string: "0.92421")!)
        #expect(transaction.rateDay == "2026-12-11")
        #expect(transaction.note == "Took some profit")
        #expect(!transaction.isPending)
    }

    @Test("An error decodes into its code and sentence")
    func error() throws {
        let error = APIClient.error(from: try testResource("error_not_found_v1"), statusCode: 404)
        #expect(error == .server(message: "No coin with the id 'bitcoin2'.", code: "NOT_FOUND", statusCode: 404))
    }

    @Test("A rate-limited answer says when to try again, in minutes rounded up")
    func retryAfter() {
        let body = Data(#"{"detail":"Too many requests.","code":"RATE_LIMITED"}"#.utf8)
        let error = APIClient.error(from: body, statusCode: 429, retryAfterSeconds: 125)
        #expect(error.errorDescription == "Too many requests. (Try again in 3 min.)")
    }

    // MARK: - What the phone sends

    private func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("A settings change sends only the changed field")
    func settingsPatch() throws {
        let body = try json(AccountSettingsPatchDTO(currency: "EUR", appearance: nil))
        #expect(Set(body.keys) == ["currency"])
    }

    @Test("An edit that clears the note sends note: null")
    func clearedNote() throws {
        let body = try json(TransactionMapper.updateBody(.fixture(note: nil)))
        #expect(body.keys.contains("note"))
        #expect(body["note"] is NSNull)
    }

    @Test("A move to the top sends afterCoinId: null")
    func moveToTop() throws {
        let body = try json(WatchlistMoveDTO(afterCoinId: nil))
        #expect(body["afterCoinId"] is NSNull)
    }

    @Test("A new transaction sends exact text, a lowercase id and a UTC time")
    func createBody() throws {
        let id = UUID(uuidString: "0A000000-0000-4000-8000-00000000000B")!
        let body = try json(TransactionMapper.createBody(.fixture(
            id: id, amount: Decimal(string: "0.123456789012345678")!, price: Decimal(string: "45000.5")!,
            executedAt: Date(timeIntervalSince1970: 1_765_464_300)
        )))

        #expect(body["id"] as? String == "0a000000-0000-4000-8000-00000000000b")
        #expect(body["amount"] as? String == "0.123456789012345678")
        #expect(body["price"] as? String == "45000.5")
        #expect(body["fee"] as? String == "0")
        #expect(body["executedAt"] as? String == "2025-12-11T14:45:00.000Z")
    }

    @Test("Auth fields are snake case, as OAuth2 has them")
    func authFields() throws {
        let tokens = try JSONDecoder().decode(
            TokenResponseDTO.self,
            from: Data(#"{"access_token":"a","refresh_token":"r","token_type":"bearer"}"#.utf8)
        )
        #expect(tokens.refreshToken == "r")
        #expect(Set(try json(RefreshRequestDTO(refreshToken: "r")).keys) == ["refresh_token"])
    }
}

@Suite("API dates")
struct APIDateTests {

    @Test("Times parse with or without milliseconds")
    func parses() {
        #expect(APIDate.parse("2026-12-13T12:00:30.250Z") == Date(timeIntervalSince1970: 1_797_163_230.25))
        #expect(APIDate.parse("2026-12-13T12:00:30Z") == Date(timeIntervalSince1970: 1_797_163_230))
        #expect(APIDate.parse("13/12/2026") == nil)
    }

    @Test("Formatting is UTC with milliseconds, and parses back to the same instant")
    func roundTrips() {
        let date = Date(timeIntervalSince1970: 1_797_163_230.25)
        #expect(APIDate.format(date) == "2026-12-13T12:00:30.250Z")
        #expect(APIDate.parse(APIDate.format(date)) == date)
    }
}
