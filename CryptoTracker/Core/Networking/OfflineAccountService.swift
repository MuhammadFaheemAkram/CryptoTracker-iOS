//
//  OfflineAccountService.swift
//  CryptoTracker
//
//  Phase 7A: an account service that never connects, for SwiftUI previews.
//

import Foundation

/// Every call fails as "offline". Previews start signed out, so nothing calls it unless someone taps Sign in
/// on the canvas, which then shows the offline error, as a real phone without a network would.
@MainActor
final class OfflineAccountService: AccountService {
    func login(email: String, password: String) async throws -> AuthTokens { throw AppError.network }
    func register(name: String, email: String, password: String) async throws { throw AppError.network }
    func logout(refreshToken: String) async throws { throw AppError.network }
    func me() async throws -> MeDTO { throw AppError.network }
    func watchlist() async throws -> WatchlistDTO { throw AppError.network }
    func addToWatchlist(coinID: String) async throws -> WatchlistDTO { throw AppError.network }
    func removeFromWatchlist(coinID: String) async throws -> WatchlistDTO { throw AppError.network }
    func moveInWatchlist(coinID: String, after: String?) async throws -> WatchlistDTO { throw AppError.network }
    func importWatchlist(_ items: [WatchlistItemDTO]) async throws -> WatchlistDTO { throw AppError.network }
    func settings() async throws -> AccountSettingsDTO { throw AppError.network }
    func updateSettings(_ patch: AccountSettingsPatchDTO) async throws -> AccountSettingsDTO { throw AppError.network }
    func transactions(cursor: String?) async throws -> TransactionPageDTO { throw AppError.network }
    func createTransaction(_ body: TransactionCreateDTO) async throws -> TransactionDTO { throw AppError.network }
    func updateTransaction(id: String, _ body: TransactionUpdateDTO) async throws -> TransactionDTO { throw AppError.network }
    func deleteTransaction(id: String) async throws { throw AppError.network }
}
