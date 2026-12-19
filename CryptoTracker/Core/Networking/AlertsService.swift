//
//  AlertsService.swift
//  CryptoTracker
//
//  Phase 7B: price alerts, notifications and this phone's device row on the server.
//

import Foundation

/// The alert endpoints (login required). A protocol, like `AccountService`, so tests play the server.
@MainActor
protocol AlertsService: AnyObject {
    func alerts() async throws -> AlertsResponseDTO
    func createAlert(_ body: AlertCreateDTO) async throws -> AlertDTO
    func updateAlert(id: String, _ body: AlertPatchDTO) async throws -> AlertDTO
    func deleteAlert(id: String) async throws

    func notifications(limit: Int?, cursor: String?) async throws -> NotificationsPageDTO
    func markRead(id: String) async throws
    func markAllRead() async throws -> ReadAllDTO

    /// `PUT /v1/me/devices/{installationId}`: where this person is signed in, and where to push.
    func registerDevice(installationID: String, _ body: DeviceRegisterDTO) async throws
}

@MainActor
final class APIAlertsService: AlertsService {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func alerts() async throws -> AlertsResponseDTO {
        try await client.send(.get("me/alerts"))
    }

    func createAlert(_ body: AlertCreateDTO) async throws -> AlertDTO {
        try await client.send(.json("POST", "me/alerts", body))
    }

    func updateAlert(id: String, _ body: AlertPatchDTO) async throws -> AlertDTO {
        try await client.send(.json("PATCH", "me/alerts/\(id)", body))
    }

    func deleteAlert(id: String) async throws {
        try await client.sendWithoutResponse(.bodyless("DELETE", "me/alerts/\(id)"))
    }

    func notifications(limit: Int?, cursor: String?) async throws -> NotificationsPageDTO {
        var query: [URLQueryItem] = []
        if let limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await client.send(.get("me/notifications", query: query))
    }

    func markRead(id: String) async throws {
        try await client.sendWithoutResponse(.bodyless("POST", "me/notifications/\(id)/read"))
    }

    func markAllRead() async throws -> ReadAllDTO {
        try await client.send(.bodyless("POST", "me/notifications/read-all"))
    }

    func registerDevice(installationID: String, _ body: DeviceRegisterDTO) async throws {
        try await client.sendWithoutResponse(.json("PUT", "me/devices/\(installationID)", body))
    }
}
