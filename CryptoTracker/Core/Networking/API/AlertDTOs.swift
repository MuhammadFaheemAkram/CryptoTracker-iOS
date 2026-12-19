//
//  AlertDTOs.swift
//  CryptoTracker
//
//  Phase 7B: price alerts, notifications and devices, exactly as the API sends them (API_CONTRACT.md).
//

import Foundation

// MARK: - Price alerts

/// One alert as `GET /v1/me/alerts` lists it. Money is text (`price`), a percentage a number (`percent`).
nonisolated struct AlertDTO: Codable, Sendable, Equatable {
    let id: String
    let coinId: String
    /// `PRICE_ABOVE`, `PRICE_BELOW`, `CHANGE_UP`, `CHANGE_DOWN`. Text, so a kind a later server adds is
    /// skipped by the mapper instead of failing the whole list.
    let kind: String
    let price: String?
    let currency: String?
    let percent: Double?
    let `repeat`: Bool?
    let status: String?
    let armed: Bool?
    let triggerCount: Int?
}

/// `GET /v1/me/alerts`: newest first, and how many one person may have (50).
nonisolated struct AlertsResponseDTO: Decodable, Sendable, Equatable {
    let alerts: [AlertDTO]
    let limit: Int?
}

/// `POST /v1/me/alerts`. The id is made on the phone: a retry is the same alert, never a second one.
/// Only the fields of the alert's family are sent (a price alert has no `percent`, and the server refuses a
/// mismatch), so nil fields are left out rather than sent as null.
nonisolated struct AlertCreateDTO: Encodable, Sendable, Equatable {
    let id: String
    let coinId: String
    let kind: String
    let price: String?
    let currency: String?
    let percent: Double?
    let `repeat`: Bool
}

/// `PATCH /v1/me/alerts/{id}`: only what changed. 7B only pauses and resumes.
nonisolated struct AlertPatchDTO: Encodable, Sendable, Equatable {
    let status: String
}

// MARK: - Notifications

/// One fired alert, as `GET /v1/me/notifications` lists it AND as the stream's `alert` message carries it
/// (the protocol promises the same shape, so one DTO decodes both).
nonisolated struct NotificationDTO: Codable, Sendable, Equatable {
    let id: String
    let kind: String?
    /// nil once the alert was deleted; the notification stays.
    let alertId: String?
    let coinId: String?
    /// Written by the server, ready to show ("Bitcoin above €65,000"): a push can't be formatted by the app,
    /// so the list shows the same words the push did.
    let title: String
    let body: String
    let data: NotificationDataDTO?
    let quotedAt: String?
    let createdAt: String
    let readAt: String?
}

/// The same facts as values, for the app's own use. Mixed types on purpose: money as text, percentages as
/// numbers, and a target that is one or the other depending on the alert's kind.
nonisolated struct NotificationDataDTO: Codable, Sendable, Equatable {
    let alertId: String?
    let alertKind: String?
    let coinId: String?
    let currency: String?
    let target: String?
    let targetPct: Double?
    let value: String?
    let change24hPct: Double?
    let priceUsd: String?
}

/// `GET /v1/me/notifications?limit=&cursor=`: newest first, with the unread count for the bell.
nonisolated struct NotificationsPageDTO: Decodable, Sendable, Equatable {
    let notifications: [NotificationDTO]
    let unreadCount: Int
    let nextCursor: String?
}

/// `POST /v1/me/notifications/read-all`.
nonisolated struct ReadAllDTO: Decodable, Sendable, Equatable {
    let marked: Int
}

// MARK: - Devices

/// `PUT /v1/me/devices/{installationId}`. Every field is sent, null included: the server reads a missing
/// `pushToken` as a malformed body, and `null` as "this phone gets no pushes".
nonisolated struct DeviceRegisterDTO: Encodable, Sendable, Equatable {
    let platform: String
    let pushToken: String?
    let appVersion: String
    let osVersion: String
    let locale: String?
    let timeZone: String

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(platform, forKey: .platform)
        try container.encode(pushToken, forKey: .pushToken)
        try container.encode(appVersion, forKey: .appVersion)
        try container.encode(osVersion, forKey: .osVersion)
        try container.encode(locale, forKey: .locale)
        try container.encode(timeZone, forKey: .timeZone)
    }

    enum CodingKeys: String, CodingKey {
        case platform, pushToken, appVersion, osVersion, locale, timeZone
    }
}

/// One device in `GET /v1/me/devices`. The token itself never comes back (`hasPushToken`).
nonisolated struct DeviceDTO: Decodable, Sendable, Equatable {
    let installationId: String
    let platform: String
    let hasPushToken: Bool
    let appVersion: String?
    let osVersion: String?
    let locale: String?
    let timeZone: String?
    let lastSeenAt: String?
}
