//
//  AccountService.swift
//  CryptoTracker
//
//  Phase 7A: signing in, and the account's own data under `/v1/me`.
//

import Foundation

/// Everything the app sends about a person. A protocol for the same reason as `MarketService`: the sync
/// engine's tests run against an in-memory server that behaves like the real one (orders, refusals,
/// paging), with no network and no clock.
@MainActor
protocol AccountService: AnyObject {
    // Auth (no token)
    func login(email: String, password: String) async throws -> AuthTokens
    func register(name: String, email: String, password: String) async throws
    /// Best effort: the server answers 204 always. Offline, the refresh token simply expires by itself.
    func logout(refreshToken: String) async throws
    func me() async throws -> MeDTO

    // Watchlist: every answer is the WHOLE list, in the account's order.
    func watchlist() async throws -> WatchlistDTO
    /// Stars at the END (iOS's order: new stars go last, then the person drags them).
    func addToWatchlist(coinID: String) async throws -> WatchlistDTO
    func removeFromWatchlist(coinID: String) async throws -> WatchlistDTO
    func moveInWatchlist(coinID: String, after: String?) async throws -> WatchlistDTO
    func importWatchlist(_ items: [WatchlistItemDTO]) async throws -> WatchlistDTO

    // Settings
    func settings() async throws -> AccountSettingsDTO
    func updateSettings(_ patch: AccountSettingsPatchDTO) async throws -> AccountSettingsDTO

    // Portfolio
    func transactions(cursor: String?) async throws -> TransactionPageDTO
    func createTransaction(_ body: TransactionCreateDTO) async throws -> TransactionDTO
    func updateTransaction(id: String, _ body: TransactionUpdateDTO) async throws -> TransactionDTO
    func deleteTransaction(id: String) async throws
}

@MainActor
final class APIAccountService: AccountService {
    private let client: APIClient
    private let installationID: String

    init(client: APIClient, installationID: String = InstallationID.current()) {
        self.client = client
        self.installationID = installationID
    }

    func login(email: String, password: String) async throws -> AuthTokens {
        var request = APIRequest.form("auth/login", ["username": email, "password": password])
        // Ties the login to this installation: an older session on it ends (a shared phone).
        request.headers["X-Installation-ID"] = installationID
        let dto: TokenResponseDTO = try await client.send(request)
        return AuthTokens(accessToken: dto.accessToken, refreshToken: dto.refreshToken)
    }

    func register(name: String, email: String, password: String) async throws {
        try await client.sendWithoutResponse(
            .json("POST", "auth/register", RegisterRequestDTO(name: name, email: email, password: password), isAuthenticated: false)
        )
    }

    func logout(refreshToken: String) async throws {
        try await client.sendWithoutResponse(
            .json("POST", "auth/logout", RefreshRequestDTO(refreshToken: refreshToken), isAuthenticated: false)
        )
    }

    func me() async throws -> MeDTO {
        try await client.send(.get("me"))
    }

    func watchlist() async throws -> WatchlistDTO {
        try await client.send(.get("me/watchlist"))
    }

    func addToWatchlist(coinID: String) async throws -> WatchlistDTO {
        try await client.send(.bodyless("PUT", "me/watchlist/\(coinID)"))
    }

    func removeFromWatchlist(coinID: String) async throws -> WatchlistDTO {
        try await client.send(.bodyless("DELETE", "me/watchlist/\(coinID)"))
    }

    func moveInWatchlist(coinID: String, after: String?) async throws -> WatchlistDTO {
        try await client.send(.json("POST", "me/watchlist/\(coinID)/move", WatchlistMoveDTO(afterCoinId: after)))
    }

    func importWatchlist(_ items: [WatchlistItemDTO]) async throws -> WatchlistDTO {
        try await client.send(.json("POST", "me/watchlist/import", WatchlistImportDTO(items: items)))
    }

    func settings() async throws -> AccountSettingsDTO {
        try await client.send(.get("me/settings"))
    }

    func updateSettings(_ patch: AccountSettingsPatchDTO) async throws -> AccountSettingsDTO {
        try await client.send(.json("PATCH", "me/settings", patch))
    }

    func transactions(cursor: String?) async throws -> TransactionPageDTO {
        var query = [URLQueryItem(name: "limit", value: "200")]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await client.send(.get("me/portfolio/transactions", query: query))
    }

    func createTransaction(_ body: TransactionCreateDTO) async throws -> TransactionDTO {
        try await client.send(.json("POST", "me/portfolio/transactions", body))
    }

    func updateTransaction(id: String, _ body: TransactionUpdateDTO) async throws -> TransactionDTO {
        try await client.send(.json("PATCH", "me/portfolio/transactions/\(id)", body))
    }

    func deleteTransaction(id: String) async throws {
        try await client.sendWithoutResponse(.bodyless("DELETE", "me/portfolio/transactions/\(id)"))
    }
}
