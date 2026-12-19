//
//  AccountDTOs.swift
//  CryptoTracker
//
//  Phase 7A: sign-in and the account's data (`/v1/auth`, `/v1/me`), as the API sends and expects it.
//

import Foundation

// MARK: - Auth

/// The OAuth2 token answer: the one snake_case body in the API (the standard names its fields).
nonisolated struct TokenResponseDTO: Decodable, Sendable, Equatable {
    let accessToken: String
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
    }
}

nonisolated struct RefreshRequestDTO: Encodable, Sendable {
    let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }
}

nonisolated struct RegisterRequestDTO: Encodable, Sendable {
    let name: String
    let email: String
    let password: String
}

/// `GET /v1/me`: who signed in. The id decides whether the phone's data belongs to them.
nonisolated struct MeDTO: Decodable, Sendable, Equatable {
    let id: String
    let email: String
    let name: String
}

// MARK: - Watchlist

/// Every watchlist call answers with the WHOLE list, in the account's order. The import adds a report.
nonisolated struct WatchlistDTO: Decodable, Sendable, Equatable {
    let items: [WatchlistItemDTO]
    let imported: Int?
    let alreadyThere: Int?
    let skipped: [SkippedStarDTO]?
}

nonisolated struct WatchlistItemDTO: Codable, Sendable, Equatable {
    let coinId: String
    let addedAt: String
}

nonisolated struct SkippedStarDTO: Decodable, Sendable, Equatable {
    let coinId: String
    /// `UNKNOWN_COIN` or `WATCHLIST_FULL`.
    let reason: String
}

nonisolated struct WatchlistImportDTO: Encodable, Sendable {
    /// In the order the person sees them: the server keeps that order.
    let items: [WatchlistItemDTO]
}

/// `POST /me/watchlist/{coinId}/move`: the coin it now FOLLOWS, `null` for the top. Not an index: two phones
/// dragging at once can't renumber each other's moves.
nonisolated struct WatchlistMoveDTO: Encodable, Sendable {
    let afterCoinId: String?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // Always written, also as null ("to the top"): a missing field would be a 422.
        try container.encode(afterCoinId, forKey: .afterCoinId)
    }

    enum CodingKeys: String, CodingKey { case afterCoinId }
}

// MARK: - Settings

nonisolated struct AccountSettingsDTO: Decodable, Sendable, Equatable {
    /// `USD`, `EUR`, `GBP`, `JPY`.
    let currency: String
    /// `SYSTEM`, `LIGHT`, `DARK` (Android's enum names; iOS maps its lower-case raw values).
    let appearance: String
    /// Null until the account's first change: the account never chose, so a guest's choices may go up.
    let updatedAt: String?
}

/// Only what changed. A nil field is left out of the JSON (synthesised `Encodable` skips nil optionals),
/// because an explicit `null` is a 422 here.
nonisolated struct AccountSettingsPatchDTO: Encodable, Sendable, Equatable {
    var currency: String?
    var appearance: String?
}

// MARK: - Portfolio

nonisolated struct TransactionDTO: Decodable, Sendable, Equatable {
    let id: String
    let coinId: String
    /// `BUY`, `SELL`, `TRANSFER_IN`.
    let type: String
    let amount: String
    let price: String
    let fee: String?
    let currency: String
    /// 1 USD = usdRate × currency, on `rateDate` (answer only).
    let usdRate: String?
    let rateDate: String?
    let executedAt: String
    let note: String?
}

nonisolated struct TransactionPageDTO: Decodable, Sendable, Equatable {
    /// Newest first.
    let items: [TransactionDTO]
    /// Pass back as `cursor`; null on the last page.
    let nextCursor: String?
}

nonisolated struct TransactionCreateDTO: Encodable, Sendable, Equatable {
    /// Made on the phone and kept: a retried create sends the same id and gets the stored row back.
    let id: String
    let coinId: String
    let type: String
    let amount: String
    let price: String
    let fee: String
    let currency: String
    /// With a zone ("2026-12-11T15:45:00Z").
    let executedAt: String
    let note: String?
}

nonisolated struct TransactionUpdateDTO: Encodable, Sendable, Equatable {
    let amount: String
    let price: String
    let fee: String
    let currency: String
    let executedAt: String
    let note: String?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(amount, forKey: .amount)
        try container.encode(price, forKey: .price)
        try container.encode(fee, forKey: .fee)
        try container.encode(currency, forKey: .currency)
        try container.encode(executedAt, forKey: .executedAt)
        // Always written: `"note": null` is how a note is CLEARED. Left out, the old note would stay.
        try container.encode(note, forKey: .note)
    }

    enum CodingKeys: String, CodingKey { case amount, price, fee, currency, executedAt, note }
}
