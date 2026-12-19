//
//  StreamMessages.swift
//  CryptoTracker
//
//  Phase 7B: the live stream's messages (the API's docs/STREAM_PROTOCOL.md, protocol v1).
//

import Foundation

/// What the server sends on `GET /v1/ws`. One JSON object per text frame, told apart by `"type"`.
///
/// The rule that shapes this decoder is the protocol's promise: **messages may gain fields and types at any
/// time.** So a type this app doesn't know becomes `.unknown` (ignored), extra fields are ignored by
/// `Decodable` anyway, and a frame that isn't JSON at all is skipped (`decode` returns nil) rather than ending
/// the connection.
nonisolated enum ServerMessage: Equatable, Sendable {
    /// The first message of every connection: how often the server will speak, and which throttles it takes.
    case hello(heartbeatMs: Int, throttleOptionsMs: [Int])
    /// After every subscribe: every subscribed coin as of batch `seq`. REPLACES the phone's prices.
    case snapshot(seq: Int64, quotes: [QuoteDTO])
    /// What moved since the last message, at most once per throttle. APPLIED on top.
    case quotes(seq: Int64, quotes: [QuoteDTO])
    /// Nothing else was sent for `heartbeatMs`: the connection is alive.
    case heartbeat
    /// The server is about to close; reconnect after `retryMs` (nil: don't retry by yourself).
    case closing(reason: String?, retryMs: Int?)
    /// Who this connection is signed in as now (nil after `auth: null`).
    case authed(userId: String?)
    /// The access token this connection signed in with ran out: send a fresh one.
    case authExpired
    /// One of the signed-in person's price alerts fired. Exactly an item of `GET /v1/me/notifications`.
    case alert(NotificationDTO)
    /// A message the server couldn't use. The connection stays open.
    case error(code: String, message: String?)
    case pong
    /// A type a later server added. Ignored.
    case unknown(String)

    /// The frame as a message, or nil when it isn't one (not JSON, no `type`, a known type with the wrong
    /// shape). Never throws: one bad frame must not end a good connection.
    static func decode(_ text: String) -> ServerMessage? {
        guard let data = text.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        let decoder = JSONDecoder()
        switch envelope.type {
        case "hello":
            guard let body = try? decoder.decode(HelloBody.self, from: data) else { return nil }
            return .hello(heartbeatMs: body.heartbeatMs, throttleOptionsMs: body.throttleOptionsMs ?? [])
        case "snapshot", "quotes":
            guard let body = try? decoder.decode(QuotesBody.self, from: data) else { return nil }
            return envelope.type == "snapshot"
                ? .snapshot(seq: body.seq, quotes: body.quotes)
                : .quotes(seq: body.seq, quotes: body.quotes)
        case "heartbeat":
            return .heartbeat
        case "closing":
            let body = try? decoder.decode(ClosingBody.self, from: data)
            return .closing(reason: body?.reason, retryMs: body?.retryMs)
        case "authed":
            let body = try? decoder.decode(AuthedBody.self, from: data)
            return .authed(userId: body?.userId)
        case "auth_expired":
            return .authExpired
        case "alert":
            guard let body = try? decoder.decode(AlertBody.self, from: data) else { return nil }
            return .alert(body.notification)
        case "error":
            let body = try? decoder.decode(ErrorBody.self, from: data)
            return .error(code: body?.code ?? "unknown", message: body?.message)
        case "pong":
            return .pong
        default:
            return .unknown(envelope.type)
        }
    }

    // The JSON shapes, private: the rest of the app only sees the enum.
    private struct Envelope: Decodable { let type: String }
    private struct HelloBody: Decodable {
        let heartbeatMs: Int
        let throttleOptionsMs: [Int]?
    }
    private struct QuotesBody: Decodable {
        let seq: Int64
        let quotes: [QuoteDTO]
    }
    private struct ClosingBody: Decodable {
        let reason: String?
        let retryMs: Int?
    }
    private struct AuthedBody: Decodable { let userId: String? }
    private struct AlertBody: Decodable { let notification: NotificationDTO }
    private struct ErrorBody: Decodable {
        let code: String
        let message: String?
    }
}

/// What the phone sends. Built as strings here so tests can read exactly what went on the wire.
nonisolated enum ClientMessage {
    /// Every coin the market follows, at most one `quotes` per `throttleMs` (1000 / 2000 / 5000).
    static func subscribeAll(throttleMs: Int) -> String {
        encode(SubscribeAll(type: "subscribe", coins: "all", throttleMs: throttleMs))
    }

    /// No more quotes (heartbeats continue, and so do alerts): the Paused setting.
    static func unsubscribe() -> String {
        #"{"type":"unsubscribe"}"#
    }

    /// Signs the connection in (alerts arrive), or out with nil. A real JSON `null`, not a missing key: the
    /// server reads a missing token as a malformed message.
    static func auth(token: String?) -> String {
        encode(Auth(type: "auth", token: token))
    }

    private struct SubscribeAll: Encodable {
        let type: String
        let coins: String
        let throttleMs: Int
    }

    private struct Auth: Encodable {
        let type: String
        let token: String?

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(type, forKey: .type)
            try container.encode(token, forKey: .token) // encodes nil as null (encodeIfPresent would drop it)
        }

        enum CodingKeys: String, CodingKey { case type, token }
    }

    private static func encode(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys // stable text: tests compare it
        let data = (try? encoder.encode(value)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
