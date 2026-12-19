//
//  FakeAccountServer.swift
//  CryptoTrackerTests
//
//  Phase 7A: a small in-memory copy of the API's account side, for the sync and sign-in tests.
//

import Foundation
@testable import CryptoTracker

/// Behaves like the real `/v1/me` endpoints for what the sync relies on: the watchlist keeps its order, a star
/// goes at the end, a create with an id it already has is a harmless retry, a sale needs coins held. It also
/// writes down every call (`log`), so a test can check the ORDER things were sent in.
///
/// Like a flight simulator for the sync: the same instruments as the real server, nothing actually flies.
@MainActor
final class FakeAccountServer: AccountService {
    // MARK: State
    var watchlistItems: [WatchlistItemDTO] = []
    var accountSettings = AccountSettingsDTO(currency: "USD", appearance: "SYSTEM", updatedAt: nil)
    /// Kept in insertion order, like the server's `executedAt DESC` doesn't matter to the phone.
    private(set) var stored: [String: TransactionDTO] = [:]
    var coins: Set<String> = ["bitcoin", "ethereum", "solana", "aptos", "cardano"]
    /// The page size for `GET /me/transactions` (small, so paging is exercised).
    var pageSize = 2

    // MARK: Scripting
    /// Thrown by the next call (whatever it is), then cleared.
    var failNext: AppError?
    /// Thrown by every call whose log line starts with the key.
    var failCalls: [String: AppError] = [:]
    /// Runs inside the next call, before it answers: lets a test change the phone "while the request is on its way".
    var duringNextCall: (() -> Void)?
    var loginTokens = AuthTokens(accessToken: "access", refreshToken: "refresh")
    var me = MeDTO(id: "user-1", email: "demo@cryptotracker.app", name: "Demo")

    private(set) var log: [String] = []

    private func call(_ line: String) throws {
        log.append(line)
        if let hook = duringNextCall {
            duringNextCall = nil
            hook()
        }
        if let error = failNext {
            failNext = nil
            throw error
        }
        if let rule = failCalls.first(where: { line.hasPrefix($0.key) }) {
            throw rule.value
        }
    }

    static func refused(_ code: String, _ status: Int, _ detail: String = "Refused.") -> AppError {
        .server(message: detail, code: code, statusCode: status)
    }

    // MARK: Auth
    func login(email: String, password: String) async throws -> AuthTokens {
        try call("login \(email)")
        return loginTokens
    }

    func register(name: String, email: String, password: String) async throws {
        try call("register \(email)")
    }

    func logout(refreshToken: String) async throws {
        try call("logout")
    }

    func me() async throws -> MeDTO {
        try call("me")
        return me
    }

    // MARK: Watchlist
    private var answer: WatchlistDTO { WatchlistDTO(items: watchlistItems, imported: nil, alreadyThere: nil, skipped: nil) }

    func watchlist() async throws -> WatchlistDTO {
        try call("GET watchlist")
        return answer
    }

    func addToWatchlist(coinID: String) async throws -> WatchlistDTO {
        try call("PUT \(coinID)")
        guard coins.contains(coinID) else { throw Self.refused("NOT_FOUND", 404, "No coin with the id '\(coinID)'.") }
        if !watchlistItems.contains(where: { $0.coinId == coinID }) {
            watchlistItems.append(WatchlistItemDTO(coinId: coinID, addedAt: "2026-12-13T12:00:00.000Z"))
        }
        return answer
    }

    func removeFromWatchlist(coinID: String) async throws -> WatchlistDTO {
        try call("DELETE \(coinID)")
        guard watchlistItems.contains(where: { $0.coinId == coinID }) else { throw Self.refused("NOT_FOUND", 404) }
        watchlistItems.removeAll { $0.coinId == coinID }
        return answer
    }

    func moveInWatchlist(coinID: String, after: String?) async throws -> WatchlistDTO {
        try call("MOVE \(coinID) after \(after ?? "top")")
        guard let index = watchlistItems.firstIndex(where: { $0.coinId == coinID }) else { throw Self.refused("NOT_FOUND", 404) }
        let item = watchlistItems.remove(at: index)
        if let after {
            guard let anchor = watchlistItems.firstIndex(where: { $0.coinId == after }) else {
                watchlistItems.insert(item, at: index)
                throw Self.refused("NOT_FOUND", 404)
            }
            watchlistItems.insert(item, at: anchor + 1)
        } else {
            watchlistItems.insert(item, at: 0)
        }
        return answer
    }

    func importWatchlist(_ items: [WatchlistItemDTO]) async throws -> WatchlistDTO {
        try call("IMPORT \(items.map(\.coinId).joined(separator: ","))")
        var skipped: [SkippedStarDTO] = []
        var imported = 0
        for item in items {
            guard coins.contains(item.coinId) else {
                skipped.append(SkippedStarDTO(coinId: item.coinId, reason: "UNKNOWN_COIN"))
                continue
            }
            if !watchlistItems.contains(where: { $0.coinId == item.coinId }) {
                watchlistItems.append(item)
                imported += 1
            }
        }
        return WatchlistDTO(items: watchlistItems, imported: imported, alreadyThere: items.count - imported - skipped.count, skipped: skipped)
    }

    // MARK: Settings
    func settings() async throws -> AccountSettingsDTO {
        try call("GET settings")
        return accountSettings
    }

    func updateSettings(_ patch: AccountSettingsPatchDTO) async throws -> AccountSettingsDTO {
        try call("PATCH settings \(patch.currency ?? "-") \(patch.appearance ?? "-")")
        accountSettings = AccountSettingsDTO(
            currency: patch.currency ?? accountSettings.currency,
            appearance: patch.appearance ?? accountSettings.appearance,
            updatedAt: "2026-12-13T12:00:00.000Z"
        )
        return accountSettings
    }

    // MARK: Portfolio
    /// Newest first, like the server, in pages of `pageSize`; the cursor is just the next offset.
    func transactions(cursor: String?) async throws -> TransactionPageDTO {
        try call("GET transactions \(cursor ?? "first")")
        let all = stored.values.sorted { $0.executedAt > $1.executedAt }
        let start = Int(cursor ?? "0") ?? 0
        let end = min(start + pageSize, all.count)
        return TransactionPageDTO(items: Array(all[start..<end]), nextCursor: end < all.count ? String(end) : nil)
    }

    func createTransaction(_ body: TransactionCreateDTO) async throws -> TransactionDTO {
        try call("POST \(body.type) \(body.amount) \(body.coinId)")
        if let existing = stored[body.id] { return existing } // a retry of an upload that already landed
        guard coins.contains(body.coinId) else { throw Self.refused("NOT_FOUND", 404, "No coin with the id '\(body.coinId)'.") }
        let dto = TransactionDTO(
            id: body.id, coinId: body.coinId, type: body.type, amount: body.amount, price: body.price, fee: body.fee,
            currency: body.currency, usdRate: body.currency == "USD" ? "1" : "0.9", rateDate: "2026-12-11",
            executedAt: body.executedAt, note: body.note
        )
        stored[body.id] = dto
        if heldAfter(coinID: body.coinId) < 0 {
            stored[body.id] = nil
            throw Self.refused("OVERSOLD", 422, "That sells more than you held.")
        }
        return dto
    }

    func updateTransaction(id: String, _ body: TransactionUpdateDTO) async throws -> TransactionDTO {
        try call("PATCH \(id.prefix(8)) \(body.amount)")
        guard let old = stored[id] else { throw Self.refused("NOT_FOUND", 404) }
        let dto = TransactionDTO(
            id: id, coinId: old.coinId, type: old.type, amount: body.amount, price: body.price, fee: body.fee,
            currency: body.currency, usdRate: old.usdRate, rateDate: old.rateDate, executedAt: body.executedAt, note: body.note
        )
        stored[id] = dto
        if heldAfter(coinID: old.coinId) < 0 {
            stored[id] = old
            throw Self.refused("OVERSOLD", 422)
        }
        return dto
    }

    func deleteTransaction(id: String) async throws {
        try call("DELETE \(id.prefix(8))")
        guard let old = stored.removeValue(forKey: id) else { throw Self.refused("NOT_FOUND", 404) }
        if heldAfter(coinID: old.coinId) < 0 {
            stored[id] = old
            throw Self.refused("OVERSOLD", 409, "A later sale needs this purchase.")
        }
    }

    /// The lowest balance the coin reaches in replay order (negative = oversold at some moment).
    private func heldAfter(coinID: String) -> Decimal {
        let rows = stored.values.filter { $0.coinId == coinID }.sorted {
            if $0.executedAt != $1.executedAt { return $0.executedAt < $1.executedAt }
            if ($0.type == "SELL") != ($1.type == "SELL") { return $1.type == "SELL" }
            return $0.id < $1.id
        }
        var held = Decimal.zero
        var lowest = Decimal.zero
        for row in rows {
            let amount = Decimal(string: row.amount)!
            held += row.type == "SELL" ? -amount : amount
            lowest = min(lowest, held)
        }
        return lowest
    }

    // MARK: Helpers for tests
    func store(_ transaction: Transaction) {
        stored[transaction.id.uuidString.lowercased()] = TransactionDTO(
            id: transaction.id.uuidString.lowercased(), coinId: transaction.coinID, type: transaction.type.rawValue,
            amount: Ledger.text(transaction.amount), price: Ledger.text(transaction.price), fee: Ledger.text(transaction.fee),
            currency: transaction.currency.code, usdRate: "1", rateDate: "2026-12-11",
            executedAt: APIDate.format(transaction.executedAt), note: transaction.note
        )
    }

    func clearLog() { log = [] }
}
